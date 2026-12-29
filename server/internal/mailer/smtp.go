package mailer

import (
	"bytes"
	"context"
	"crypto/tls"
	"errors"
	"fmt"
	"net"
	netmail "net/mail"
	"net/netip"
	"os"
	"strings"
	"sync/atomic"
	"time"
	"unicode"

	"github.com/wneessen/go-mail"
	"github.com/wneessen/go-mail/smtp"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/ids"
)

type smtpSettings struct {
	host           string
	port           int
	secure         bool // 一連線就加密。false 時正式環境必須使用 STARTTLS
	user, password string
	from           string
}

// smtpTimeouts 的預設值與 nodemailer 相同。
type smtpTimeouts struct {
	connect  time.Duration // 建立連線，包含查詢網域名稱
	greeting time.Duration // 連上後等伺服器的第一行
	idle     time.Duration // 之後多久沒有任何資料往來
}

var nodemailerTimeouts = smtpTimeouts{connect: 2 * time.Minute, greeting: 30 * time.Second, idle: 10 * time.Minute}

func (s *Service) sendSMTP(ctx context.Context, m Message) (string, error) {
	msg, err := s.compose(m)
	if err != nil {
		return "", err
	}
	// 讀不到額外憑證時主程式啟動已經警告過，這裡照樣只信任系統憑證。
	roots, _ := config.ExtraCAs(s.d.Env)
	secure := &tls.Config{ServerName: s.smtp.host, RootCAs: roots, MinVersion: tls.VersionTLS12}
	policy := mail.TLSOpportunistic
	if s.d.Env.Production() {
		// SMTP_SECURE=false 選的是 STARTTLS，不能因為對方省略 STARTTLS 就把
		// 登入密碼與私人報表改成明文送出。開發環境仍可使用本機郵件替身。
		policy = mail.TLSMandatory
	}
	options := []mail.Option{
		mail.WithTLSPolicy(policy), mail.WithTLSConfig(secure), mail.WithHELO(heloName()),
		mail.WithTimeout(s.timeouts.connect), mail.WithDialContextFunc(s.dialer(secure)),
		// nodemailer 不送這兩個指令，有些伺服器也不支援。
		mail.WithoutNoop(), mail.WithoutRset(),
	}
	if s.smtp.secure {
		options = append(options, mail.WithSSL()) // 連線已由 dialer 加密，不再嘗試 STARTTLS
	}
	client, err := mail.NewClient(s.smtp.host, append(options, mail.WithPort(s.smtp.port))...)
	if err != nil {
		return "", err
	}
	session, err := client.DialToSMTPClientWithContext(ctx)
	if err != nil {
		return "", err
	}
	defer func() { _ = client.CloseWithSMTPClient(session) }()
	if err := s.login(session); err != nil {
		return "", err
	}
	// 伺服器已經收下之後才發生的錯誤不算失敗，否則改用備援會讓收件人收到兩封。
	if err := client.SendWithSMTPClient(session, msg); err != nil && !msg.IsDelivered() {
		return "", err
	}
	return msg.GetMessageID(), nil
}

var newlines = strings.NewReplacer("\r\n", " ", "\n", " ", "\r", " ")

// compose 產生信件。標頭都由 go-mail 編碼，名稱或主旨夾帶換行也不會多出標頭。
func (s *Service) compose(m Message) (*mail.Msg, error) {
	if strings.ContainsFunc(m.To, unicode.IsControl) {
		return nil, errors.New("收件人不能包含換行或其他控制字元")
	}
	from, err := netmail.ParseAddress(s.FormatFromAddress(s.smtp.from))
	if err != nil {
		return nil, fmt.Errorf("寄件人格式錯誤: %w", err)
	}
	msg := mail.NewMsg(mail.WithNoDefaultUserAgent())
	msg.FromMailAddress(from)
	// 不解析收件人，直接當成一個地址。解析會拒絕 a..b@example.com 這類實際存在的地址。
	msg.ToMailAddress(&netmail.Address{Address: m.To})
	msg.Subject(newlines.Replace(m.Subject))
	msg.SetDateWithValue(s.d.Now())
	msg.SetMessageIDWithValue(ids.UUID() + from.Address[strings.LastIndex(from.Address, "@"):])
	if m.Text == "" {
		msg.SetBodyString(mail.TypeTextHTML, m.HTML)
	} else { // 信箱採用最後一個看得懂的版本，所以 HTML 放後面
		msg.SetBodyString(mail.TypeTextPlain, m.Text)
		msg.AddAlternativeString(mail.TypeTextHTML, m.HTML)
	}
	for _, image := range m.Images { // 識別碼要有角括號，否則有些信箱對不上 cid:
		msg.EmbedReadSeeker(image.Name, bytes.NewReader(image.PNG), mail.WithFileContentID("<"+image.ID+">"), mail.WithFileContentType(pngType))
	}
	return msg, nil
}

// login 依 nodemailer 的順序選擇登入方式。伺服器沒有宣告支援登入時直接寄送。
func (s *Service) login(session *smtp.Client) error {
	allowed, mechanisms := session.Extension("AUTH")
	if s.smtp.user == "" || !allowed {
		return nil
	}
	if s.smtp.password == "" {
		return errors.New("SMTP_PASSWORD 沒有設定")
	}
	offered := map[string]bool{}
	for _, name := range strings.Fields(strings.ToUpper(mechanisms)) {
		offered[name] = true
	}
	user, password, host := s.smtp.user, s.smtp.password, s.smtp.host
	// 最後的 true 允許開發環境的本機替身不加密；正式環境已由 TLSMandatory
	// 或 implicit TLS 確認加密後，才會走到這裡。
	auth := smtp.PlainAuth("", user, password, host, true)
	switch {
	case offered["PLAIN"]:
	case offered["LOGIN"]:
		auth = smtp.LoginAuth(user, password, host, true)
	case offered["CRAM-MD5"]:
		auth = smtp.CRAMMD5Auth(user, password)
	}
	return session.Auth(auth)
}

// heloName 對應 nodemailer 的 _getHostname。容器的主機名稱通常不是完整網域，
// 直接送出會被部分郵件伺服器拒絕。
func heloName() string {
	name, _ := os.Hostname()
	if !strings.Contains(name, ".") {
		return "[127.0.0.1]"
	}
	if ip, err := netip.ParseAddr(name); err == nil && ip.Is4() {
		return "[" + name + "]"
	}
	return name
}

func (s *Service) dialer(secure *tls.Config) mail.DialContextFunc {
	return func(ctx context.Context, network, address string) (net.Conn, error) {
		conn, err := (&net.Dialer{}).DialContext(ctx, network, address)
		if err != nil {
			return nil, err
		}
		if s.smtp.secure {
			encrypted := tls.Client(conn, secure)
			if err := encrypted.HandshakeContext(ctx); err != nil {
				return nil, errors.Join(err, conn.Close())
			}
			conn = encrypted
		}
		return newIdleConn(conn, s.timeouts), nil
	}
}

// idleConn 在太久沒有資料往來時中斷連線。
//
// go-mail 只有一個從頭算到尾的期限，大一點的信在慢速連線上會被中斷，
// 所以忽略它設定的期限，改成和 nodemailer 一樣看閒置時間。
type idleConn struct {
	net.Conn
	idle    time.Duration
	timer   *time.Timer
	expired atomic.Bool
}

func newIdleConn(conn net.Conn, t smtpTimeouts) *idleConn {
	c := &idleConn{Conn: conn, idle: t.idle}
	c.timer = time.AfterFunc(t.greeting, func() {
		c.expired.Store(true)
		_ = conn.Close()
	})
	return c
}

func (c *idleConn) active(n int, err error) (int, error) {
	if c.expired.Load() {
		return n, errors.New("郵件伺服器沒有回應")
	}
	if n > 0 {
		c.timer.Reset(c.idle)
	}
	return n, err
}

func (c *idleConn) Read(b []byte) (int, error)  { return c.active(c.Conn.Read(b)) }
func (c *idleConn) Write(b []byte) (int, error) { return c.active(c.Conn.Write(b)) }
func (c *idleConn) SetDeadline(time.Time) error { return nil }
func (c *idleConn) Close() error                { c.timer.Stop(); return c.Conn.Close() }
