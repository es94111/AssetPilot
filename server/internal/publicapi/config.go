package publicapi

import (
	"net/http"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/store"
)

type loginConfig struct {
	config.WebLogin
	TurnstileEnabled             bool    `json:"turnstileEnabled"`
	TurnstileVerificationEnabled bool    `json:"turnstileVerificationEnabled"`
	AppleClientID                *string `json:"appleClientId"`
	AppleEnabled                 bool    `json:"appleEnabled"`
	AppleWebEnabled              bool    `json:"appleWebEnabled,omitzero"`
	// 密碼註冊已停用，保留 false 讓舊版用戶端不顯示註冊畫面。
	RegistrationEnabled      bool `json:"registrationEnabled"`
	OAuthRegistrationEnabled bool `json:"oauthRegistrationEnabled"`
	PublicRegistration       bool `json:"publicRegistration"`
	AllowlistEnabled         bool `json:"allowlistEnabled"`
}

func (h handlers) config(r *http.Request) (*httpapi.Response, error) {
	settings, err := h.d.Auth.SystemSettings(r.Context(), h.d.Store.Pool)
	var users int64
	if err == nil {
		users, err = auth.UserCount(r.Context(), h.d.Store.Pool)
	}
	if store.IsUnavailable(err) {
		// 文字和其他 API 的 503 不同，登入頁會直接顯示。
		resp, err := noStore(httpapi.JSON(http.StatusServiceUnavailable, coded{"資料庫連線暫時不可用，請稍後再試", "DATABASE_UNAVAILABLE"}))
		if err == nil {
			resp.Header.Set("Retry-After", "5")
		}
		return resp, err
	}
	if err != nil {
		return nil, err
	}
	out := loginConfig{
		WebLogin:                     config.WebLoginConfig(h.d.Env),
		TurnstileVerificationEnabled: h.turnstile.Configured(),
		PublicRegistration:           settings.PublicRegistration,
		AllowlistEnabled:             len(settings.AllowedRegistrationEmails) > 0,
	}
	apple := config.AppleLogin(h.d.Env)
	out.AppleEnabled, out.AppleWebEnabled = apple.NativeEnabled(), apple.WebEnabled()
	if out.AppleEnabled {
		out.AppleClientID = &apple.NativeID
	}
	out.TurnstileEnabled = out.TurnstileSiteKey != nil
	out.OAuthRegistrationEnabled = users == 0 || out.PublicRegistration || out.AllowlistEnabled
	return httpapi.JSON(http.StatusOK, out)
}
