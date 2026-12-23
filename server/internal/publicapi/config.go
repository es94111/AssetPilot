package publicapi

import (
	"context"
	"errors"
	"net/http"
	"regexp"
	"strings"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/store"
)

type loginConfig struct {
	GoogleClientID               *string `json:"googleClientId"`
	GoogleCodeFlow               bool    `json:"googleCodeFlow"`
	TurnstileSiteKey             *string `json:"turnstileSiteKey"`
	TurnstileEnabled             bool    `json:"turnstileEnabled"`
	TurnstileVerificationEnabled bool    `json:"turnstileVerificationEnabled"`
	AppleClientID                *string `json:"appleClientId"`
	AppleEnabled                 bool    `json:"appleEnabled"`
	// 密碼註冊已停用，保留 false 讓舊版用戶端不顯示註冊畫面。
	RegistrationEnabled      bool `json:"registrationEnabled"`
	OAuthRegistrationEnabled bool `json:"oauthRegistrationEnabled"`
	PublicRegistration       bool `json:"publicRegistration"`
	AllowlistEnabled         bool `json:"allowlistEnabled"`
}

func (h handlers) config(r *http.Request) (*httpapi.Response, error) {
	public, allowlist, users, err := h.registration(r.Context())
	if unavailable(err) {
		// 文字和其他 API 的 503 不同，登入頁會直接顯示。
		var reject *httpapi.RejectError
		err = httpapi.RejectBody(http.StatusServiceUnavailable, retired{"資料庫連線暫時不可用，請稍後再試", "DATABASE_UNAVAILABLE"})
		if errors.As(err, &reject) {
			reject.Response.Header.Set("Retry-After", "5")
			reject.Response.Header.Set("Cache-Control", "no-store")
		}
	}
	if err != nil {
		return nil, err
	}
	env := h.d.Env
	google, apple := env.Get("GOOGLE_CLIENT_ID"), env.Get("APPLE_CLIENT_ID")
	return httpapi.JSON(http.StatusOK, loginConfig{
		GoogleClientID:               orNull(google),
		GoogleCodeFlow:               google != "" && env.Get("GOOGLE_CLIENT_SECRET") != "",
		TurnstileSiteKey:             orNull(h.turnstile.SiteKey),
		TurnstileEnabled:             h.turnstile.SiteKey != "",
		TurnstileVerificationEnabled: h.turnstile.Configured(),
		AppleClientID:                orNull(apple),
		AppleEnabled:                 apple != "",
		OAuthRegistrationEnabled:     users == 0 || public || allowlist,
		PublicRegistration:           public,
		AllowlistEnabled:             allowlist,
	})
}

func orNull(s string) *string {
	if s == "" {
		return nil
	}
	return &s
}

// registration 讀取公開註冊、註冊允許清單與使用者人數。
func (h handlers) registration(ctx context.Context) (public, allowlist bool, users int64, err error) {
	q := dbq.New(h.d.Store.Pool)
	settings, err := q.PublicLoginSettings(ctx)
	switch {
	case errors.Is(err, pgx.ErrNoRows):
		public = true // 還沒有設定時的預設值
	case err != nil:
		return false, false, 0, err
	default:
		public = settings.PublicRegistration != nil && *settings.PublicRegistration != 0
		if settings.AllowedRegistrationEmails != nil {
			allowlist = hasAllowedEmail(*settings.AllowedRegistrationEmails)
		}
	}
	users, err = q.PublicUserCount(ctx)
	return public, allowlist, users, err
}

func unavailable(err error) bool {
	var connect *pgconn.ConnectError
	return errors.Is(err, store.ErrUnavailable) || errors.As(err, &connect)
}

var allowedDomain = regexp.MustCompile(`^\*@[a-z0-9.-]+\.[a-z]{2,}$`)

// hasAllowedEmail 回答 parseAllowedRegistrationEmails(raw).length > 0，格式錯誤的項目不算。
func hasAllowedEmail(raw string) bool {
	for item := range strings.FieldsFuncSeq(raw, func(r rune) bool { return r == ',' || r == ';' || jsin.IsSpace(r) }) {
		item = strings.ToLower(item)
		name, domain, found := strings.Cut(item, "@")
		if allowedDomain.MatchString(item) {
			return true
		}
		if found && name != "" && len(item) <= 254 && strings.Contains(domain, ".") &&
			!strings.Contains(domain, "@") && !strings.Contains(item, "..") {
			return true
		}
	}
	return false
}
