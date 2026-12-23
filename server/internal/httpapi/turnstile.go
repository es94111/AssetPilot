package httpapi

import (
	"context"
	"encoding/json"
	"io"
	"net/http"
	"net/url"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/config"
)

const turnstileURL = "https://challenges.cloudflare.com/turnstile/v0/siteverify"

// Turnstile 對應 lib/turnstile.ts，向 Cloudflare 確認真人驗證的結果。
type Turnstile struct {
	SiteKey  string // CLOUDFLARE_TURNSTILE_SITE_KEY，沒設定時為空字串
	secret   string
	client   *http.Client
	endpoint string
}

func NewTurnstile(env config.Env, client *http.Client) *Turnstile {
	return &Turnstile{
		SiteKey: env.Get("CLOUDFLARE_TURNSTILE_SITE_KEY"), secret: env.Get("CLOUDFLARE_TURNSTILE_SECRET_KEY"),
		client: client, endpoint: turnstileURL,
	}
}

// Configured 對應 isTurnstileConfigured。
func (t *Turnstile) Configured() bool { return t.SiteKey != "" && t.secret != "" }

// Partial 對應 hasAnyTurnstileConfig，兩個金鑰只要有一個就成立。
func (t *Turnstile) Partial() bool { return t.SiteKey != "" || t.secret != "" }

// Verify 對應 verifyTurnstileToken。通過時回傳空字串，否則回傳要顯示給使用者的原因。
// ip 是 ClientIPFunc 的結果。呼叫時不可在資料庫交易裡。
func (t *Turnstile) Verify(ctx context.Context, token, ip, action string) string {
	const unavailable = "真人驗證服務暫時無法使用，請稍後再試"
	switch {
	case t.secret == "":
		return "Turnstile 尚未設定完成"
	case token == "":
		return "請先完成真人驗證"
	}
	form := url.Values{"secret": {t.secret}, "response": {token}}
	if ip != "" && ip != "unknown" {
		form.Set("remoteip", ip)
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, t.endpoint, strings.NewReader(form.Encode()))
	if err != nil {
		return unavailable
	}
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	res, err := t.client.Do(req)
	if err != nil {
		return unavailable
	}
	defer func() { _ = res.Body.Close() }()
	var result struct {
		Success bool   `json:"success"`
		Action  string `json:"action"`
	}
	body, err := io.ReadAll(io.LimitReader(res.Body, 64<<10))
	if err != nil || json.Unmarshal(body, &result) != nil || res.StatusCode < 200 || res.StatusCode > 299 || !result.Success {
		return "真人驗證失敗，請重新確認"
	}
	if action != "" && result.Action != "" && result.Action != action {
		return "真人驗證用途不符，請重新確認"
	}
	return ""
}
