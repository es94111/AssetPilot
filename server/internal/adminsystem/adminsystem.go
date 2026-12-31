// Package adminsystem 是後台的系統設定、寄信服務狀態與測試、來源憑證。屬於 admin 群組。
//
// 讀取系統設定用 d.Auth.SystemSettings，這裡只負責修改與後台顯示。
package adminsystem

import (
	"errors"
	"net/http"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/mailer"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

const maxBody = 1 << 20

type handlers struct {
	d    *core.Deps
	mail *mailer.Service
}

// Register 登記這個套件的 API。
func Register(rt *httpapi.Router, d *core.Deps) {
	h := handlers{d, mailer.From(d)}
	admin := func(pattern string, handle func(*http.Request, auth.Identity) (*httpapi.Response, error)) {
		rt.API("admin", pattern, d.Access.Admin(handle))
	}
	admin("GET /api/admin/system-settings", h.getSettings)
	admin("PUT /api/admin/system-settings", h.putSettings)
	admin("GET /api/admin/email-providers", h.providers)
	admin("POST /api/admin/test-email", h.testEmail)
	admin("GET /api/admin/certs", h.getCerts)
	admin("POST /api/admin/certs/origin", h.putOrigin)
	admin("DELETE /api/admin/certs/origin", h.deleteOrigin)
	admin("POST /api/admin/certs/origin/ca", h.putCA)
	admin("DELETE /api/admin/certs/origin/ca", h.deleteCA)
}

func badRequest(text string) error { return httpapi.Reject(http.StatusBadRequest, text) }

type configured struct {
	SMTP   bool `json:"smtp"`
	Resend bool `json:"resend"`
}

func (h handlers) providers(*http.Request, auth.Identity) (*httpapi.Response, error) {
	p := h.mail.ActiveProviders()
	return httpapi.JSON(http.StatusOK, struct {
		Primary    string     `json:"primary"`
		Fallback   string     `json:"fallback"`
		Configured configured `json:"configured"`
	}{p.Primary, p.Fallback, configured{h.mail.ProviderConfigured(mailer.SMTP), h.mail.ProviderConfigured(mailer.Resend)}})
}

func (h handlers) testEmail(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	to, err := dbq.New(h.d.Store.Pool).AdminSystemUserEmail(r.Context(), id.OwnerID)
	if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		return nil, err
	}
	if to == "" {
		return nil, badRequest("目前管理員未設定 Email，無法寄送測試信")
	}
	zone, err := usertime.Location(id.Timezone)
	if err != nil {
		return nil, err
	}
	m, err := testLetter(to, config.MailLinkOrigin(h.d.Env), h.d.Now().In(zone))
	if err != nil {
		return nil, err
	}
	sent, err := h.mail.SendStatsEmail(r.Context(), mailer.For(to, m))
	if errors.Is(err, mailer.ErrNotConfigured) {
		return nil, httpapi.Reject(http.StatusServiceUnavailable, "寄信服務未設定（請設定 EMAIL_PROVIDER_PRIMARY 環境變數）")
	}
	if err != nil { // 管理員要靠寄信服務回的原因修正設定
		return nil, httpapi.Reject(http.StatusInternalServerError, err.Error())
	}
	return httpapi.JSON(http.StatusOK, struct {
		Success  bool   `json:"success"`
		Provider string `json:"provider"`
		To       string `json:"to"`
	}{true, sent.Provider, to})
}
