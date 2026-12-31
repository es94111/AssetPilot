// Package mailer 寄送 Email，對應 lib/emailService.ts。
//
// 通道有 smtp 和 resend 兩種，由 EMAIL_PROVIDER_PRIMARY 與 EMAIL_PROVIDER_FALLBACK 指定。
// 寄信會連線到外部，不可以放在資料庫交易裡，因為 InTx 遇到死結會整段重跑。
package mailer

import (
	"cmp"
	"context"
	"errors"
	"regexp"
	"strconv"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/letter"
)

// 通道名稱，也是回應裡 provider 欄位的值。
const (
	SMTP   = "smtp"
	Resend = "resend"
)

// ErrNotConfigured 代表沒有任何可用的通道，對應 sendStatsEmail 回傳 null。
var ErrNotConfigured = errors.New("寄信服務未設定")

// Message 是一封 HTML 信件。To 一律當成單一收件人，不會依逗號拆成好幾位。
type Message struct {
	To      string
	Subject string
	HTML    string
	Text    string  // 純文字版，給不顯示 HTML 的信箱與螢幕報讀。空字串就不附
	Images  []Image // HTML 用 cid:ID 引用的圖片，跟著信一起寄，不用連到網站讀取
}

// Image 是信件裡的圖片。
type Image = letter.Image

// For 把寫好的信寄給一個人。
func For(to string, m letter.Letter) Message {
	return Message{To: to, Subject: m.Subject, HTML: m.HTML, Text: m.Text, Images: m.Images}
}

// Delivery 是寄出後的結果。ID 是 Message-ID 或 Resend 的信件編號，可能是空字串。
type Delivery struct {
	Provider string
	ID       string
}

// Providers 是目前可用的通道，沒有時是空字串。
type Providers struct {
	Primary  string
	Fallback string
}

// Any 對應 hasAny。
func (p Providers) Any() bool { return p.Primary != "" || p.Fallback != "" }

// Service 在建立時讀取設定，之後不再改變，和 Node 載入模組時讀取一次相同。
type Service struct {
	d                 *core.Deps
	primary, fallback string
	senderName        string
	smtp              smtpSettings
	resendKey         string
	resendFrom        string
	timeouts          smtpTimeouts
}

// From 取得整個程式共用的一份。
func From(d *core.Deps) *Service { return core.Shared(d, New) }

func New(d *core.Deps) *Service {
	env := d.Env.Get
	return &Service{
		d: d, primary: env("EMAIL_PROVIDER_PRIMARY"), fallback: env("EMAIL_PROVIDER_FALLBACK"),
		senderName: jsin.Trim(env("EMAIL_SENDER_NAME")),
		smtp: smtpSettings{
			host: env("SMTP_HOST"), port: cmp.Or(parseInt(env("SMTP_PORT")), 587), secure: truthy.MatchString(env("SMTP_SECURE")),
			user: env("SMTP_USER"), password: env("SMTP_PASSWORD"),
			from: cmp.Or(env("SMTP_FROM"), env("SMTP_USER"), "noreply@localhost"),
		},
		resendKey: env("RESEND_API_KEY"), resendFrom: env("RESEND_FROM_EMAIL"),
		timeouts: nodemailerTimeouts,
	}
}

var (
	truthy        = regexp.MustCompile(`(?i)^(1|true|yes)$`)
	leadingNumber = regexp.MustCompile(`^[+-]?\d+`)
)

// parseInt 對應 Number.parseInt(s, 10)，不是數字時回傳 0。
func parseInt(s string) int {
	n, _ := strconv.Atoi(leadingNumber.FindString(jsin.Trim(s)))
	return n
}

// ProviderConfigured 對應 isProviderConfigured。
func (s *Service) ProviderConfigured(name string) bool {
	switch name {
	case SMTP:
		return s.smtp.host != ""
	case Resend:
		return s.resendKey != "" && s.resendFrom != ""
	}
	return false
}

// ActiveProviders 對應 getActiveEmailProviders。設定不完整的通道視為沒有。
func (s *Service) ActiveProviders() Providers {
	var p Providers
	if s.ProviderConfigured(s.primary) {
		p.Primary = s.primary
	}
	if s.fallback != p.Primary && s.ProviderConfigured(s.fallback) {
		p.Fallback = s.fallback
	}
	return p
}

// FormatFromAddress 對應 formatFromAddress：地址沒有自帶名稱時，補上 EMAIL_SENDER_NAME。
func (s *Service) FormatFromAddress(raw string) string {
	if raw == "" || s.senderName == "" || strings.Contains(raw, "<") {
		return raw
	}
	return `"` + strings.NewReplacer(`\`, `\\`, `"`, `\"`).Replace(s.senderName) + `" <` + raw + `>`
}

// SendStatsEmail 對應 sendStatsEmail：先用主要通道，失敗才改用備援。
//
// 沒有可用的通道時回傳 ErrNotConfigured。兩個通道都失敗時，回傳備援的錯誤。
// SMTP 伺服器沒有回應時可能等上好幾分鐘，使用者中途離開也要寄完的話，
// 呼叫端要傳入 context.WithoutCancel。
func (s *Service) SendStatsEmail(ctx context.Context, m Message) (Delivery, error) {
	p := s.ActiveProviders()
	if !p.Any() {
		return Delivery{}, ErrNotConfigured
	}
	if p.Primary != "" {
		out, err := s.send(ctx, p.Primary, m)
		if err == nil || p.Fallback == "" {
			return out, err
		}
	}
	return s.send(ctx, p.Fallback, m)
}

// SendLetter 把寫好的信寄給一個人，回傳 nil 才代表已經寄出。
func (s *Service) SendLetter(ctx context.Context, to string, m letter.Letter) error {
	_, err := s.SendStatsEmail(ctx, For(to, m))
	return err
}

func (s *Service) send(ctx context.Context, provider string, m Message) (Delivery, error) {
	deliver := s.sendSMTP
	if provider == Resend {
		deliver = s.sendResend
	}
	id, err := deliver(ctx, m)
	if err != nil {
		return Delivery{}, err
	}
	return Delivery{Provider: provider, ID: id}, nil
}
