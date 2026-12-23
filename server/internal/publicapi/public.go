package publicapi

import (
	_ "embed"
	"encoding/json/jsontext"
	"encoding/json/v2"
	"net/http"

	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
)

type handlers struct {
	d         *core.Deps
	turnstile *httpapi.Turnstile
	changelog *changelog
}

// RegisterPublic 登記公開的小端點，群組名稱 public。
//
// 資料庫或登入檢查還沒組裝時，需要它們的端點先不登記，繼續由 Next.js 處理。
func RegisterPublic(rt *httpapi.Router, d *core.Deps) {
	h := handlers{d, httpapi.NewTurnstile(d.Env, d.HTTP), newChangelog(d, "changelog.json")}
	rt.API("public", "GET /api/health", health)
	rt.API("public", "GET /api/external-apis", externalAPIs)
	rt.API("public", "GET /api/sentry-config", h.sentryConfig)
	rt.API("public", "POST /api/i18n/locale", h.locale)
	rt.API("public", "POST /monitoring", h.tunnel)
	if d.Store != nil {
		rt.API("public", "GET /api/config", h.config)
	}
	if d.Access != nil {
		rt.API("public", "GET /api/changelog", d.Access.User(h.changelog.get, access.SkipAutomatic()))
		rt.API("public", "POST /api/system/update-app", d.Access.Admin(updateApp))
	}
}

func health(*http.Request) (*httpapi.Response, error) {
	return noStore(httpapi.JSON(http.StatusOK, struct {
		Status string `json:"status"`
	}{"ok"}))
}

// externalAPIList 是 lib/external-apis.json 的副本，TestExternalAPIsMatchNode 確認兩份相同。
//
//go:embed external-apis.json
var externalAPIList []byte

type externalAPI struct {
	Name         string  `json:"name"`
	Description  string  `json:"description"`
	URL          string  `json:"url"`
	Attribution  *string `json:"attribution"`
	SupportsFree bool    `json:"supportsFree"`
	SupportsPaid bool    `json:"supportsPaid"`
}

// externalAPIs 不檢查登入狀態是否有效，與 Node 相同；入口只擋下完全沒有 Cookie 的請求。
func externalAPIs(*http.Request) (*httpapi.Response, error) {
	var body struct {
		APIs []externalAPI `json:"apis"`
	}
	if err := json.Unmarshal(externalAPIList, &body.APIs); err != nil {
		return nil, err
	}
	resp, err := httpapi.JSON(http.StatusOK, body)
	if err == nil {
		resp.Header.Set("Cache-Control", "public, max-age=3600")
	}
	return resp, err
}

func updateApp(*http.Request, auth.Identity) (*httpapi.Response, error) {
	return nil, httpapi.Reject(http.StatusNotImplemented, "系統更新功能在 Next.js 執行環境中不支援，請使用 Docker 或 PM2 管理服務更新")
}

func (h handlers) sentryConfig(*http.Request) (*httpapi.Response, error) {
	var dsn *string
	if s := sentryDSN(h.d.Env); s != "" {
		dsn = &s
	}
	environment := h.d.Env.Get("SENTRY_ENVIRONMENT")
	if environment == "" {
		environment = h.d.Env.Get("NODE_ENV")
	}
	if environment == "" {
		environment = "production"
	}
	return noStore(httpapi.JSON(http.StatusOK, struct {
		DSN         *string        `json:"dsn"`
		Environment string         `json:"environment"`
		SampleRate  jsontext.Value `json:"tracesSampleRate"`
	}{dsn, environment, sampleRate(h.d.Env)}))
}
