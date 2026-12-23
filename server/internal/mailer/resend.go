package mailer

import (
	"cmp"
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/url"

	"github.com/resend/resend-go/v3"
)

const maxReply = 1 << 20

// 這兩句是 Node 的 resend 套件回傳的文字，管理員寄測試信失敗時會看到。
var (
	errResendUnreachable = errors.New("Unable to fetch data. The request could not be resolved.")                                        //nolint:staticcheck // 與 Node 逐字相同
	errResendBroken      = errors.New("Internal server error. We are unable to process your request right now, please try again later.") //nolint:staticcheck // 與 Node 逐字相同
)

// sendResend 用 resend-go 組出請求，回應則自己讀：套件會改寫錯誤文字，
// 也會丟掉不是 JSON 的錯誤，和 Node 顯示的內容不同。
func (s *Service) sendResend(ctx context.Context, m Message) (string, error) {
	base, err := url.Parse(cmp.Or(s.d.Env.Get("RESEND_BASE_URL"), "https://api.resend.com") + "/")
	if err != nil {
		return "", errResendUnreachable
	}
	client := resend.NewCustomClient(s.d.HTTP, s.resendKey)
	client.BaseURL = base
	req, err := client.NewRequest(ctx, http.MethodPost, "emails", resend.SendEmailRequest{
		From: s.FormatFromAddress(s.resendFrom), To: []string{m.To}, Subject: m.Subject, Html: m.HTML,
	})
	if err != nil {
		return "", err
	}
	res, err := s.d.HTTP.Do(req)
	if err != nil {
		return "", errResendUnreachable
	}
	defer func() { _ = res.Body.Close() }()
	var reply struct {
		ID      string `json:"id"`
		Message string `json:"message"`
	}
	err = json.NewDecoder(io.LimitReader(res.Body, maxReply)).Decode(&reply)
	switch ok := res.StatusCode >= 200 && res.StatusCode < 300; {
	case ok && err != nil:
		return "", errResendUnreachable
	case ok:
		return reply.ID, nil
	case err != nil:
		return "", errResendBroken
	}
	return "", errors.New(cmp.Or(reply.Message, "Resend 寄送失敗"))
}
