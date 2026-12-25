// Package mcpserver 是給 AI 工具使用的 MCP 端點 /api/mcp，對應 app/api/mcp/route.ts、
// lib/mcpServer.ts 與 lib/mcpOpenAiCompatibility.ts。
//
// 每個請求各自獨立，不保留連線，也不核發工作階段編號。一個請求經過三層：
//
//	route.go、http.go   來源、憑證、標頭、批次與回應格式。和 Node 使用的套件逐字相同
//	session.go          用官方 Go SDK 執行 initialize、ping、tools/list、tools/call
//	tools.go 與其他     工具的說明、參數與實作
//
// SDK 的預設行為和 Node 不同，所以工具清單、協定版本與錯誤文字都由這裡決定：
//
//   - SDK 依名稱排列工具，而且會省略 readOnlyHint: false。Node 依登記的順序，每一項都寫出來。
//   - SDK 不接受 2024-10-07，另外多接受 2026-07-28。這裡只接受 supportedVersions。
//   - SDK 會多宣告 logging 能力。
//   - SDK 不支援新協定的批次請求。Node 任何版本都接受。
//
// 新增或修改工具時改 tools.go 的 catalog。同一份定義產生給 AI 工具看的 JSON Schema，也用來檢查參數。
// 原有工具由 testdata/cases/mcp.mjs 的標準答案逐字核對。新增工具和說明調整見 PARITY.md。
package mcpserver

import (
	"cmp"
	"net/http"
	"regexp"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/mcpauth"
)

// Register 登記 mcp 群組。
func Register(rt *httpapi.Router, d *core.Deps) {
	h := handlers{d, mcpauth.From(d)}
	version := cmp.Or(config.AppVersion(), "0.0") // 映像裡的檔案不會變，啟動時讀一次
	rt.API("mcp", "POST /api/mcp", h.guard(func(r *http.Request, who *mcpauth.Credential) (*httpapi.Response, error) {
		return newEndpoint(d, who, version).respond(r), nil
	}))
	rt.API("mcp", "GET /api/mcp", h.guard(notAllowed))
	rt.API("mcp", "DELETE /api/mcp", h.guard(notAllowed))
	rt.API("mcp", "OPTIONS /api/mcp", h.checkOrigin(func(*http.Request) (*httpapi.Response, error) {
		return httpapi.Empty(http.StatusNoContent), nil
	}))
}

type handlers struct {
	d    *core.Deps
	auth *mcpauth.Service
}

// notAllowed 告訴 AI 工具這裡不提供 GET 的事件串流，也沒有工作階段可以刪除。
func notAllowed(*http.Request, *mcpauth.Credential) (*httpapi.Response, error) {
	return httpapi.JSON(http.StatusMethodNotAllowed, map[string]string{"error": "Method Not Allowed"})
}

// withCORS 對應 withMcpCors。
func withCORS(r *http.Request, resp *httpapi.Response) *httpapi.Response {
	resp.Header.Set("Access-Control-Allow-Headers", "Authorization, Content-Type, Accept, MCP-Protocol-Version, MCP-Session-Id, Last-Event-ID")
	resp.Header.Set("Access-Control-Allow-Methods", "POST, GET, DELETE, OPTIONS")
	resp.Header.Set("Access-Control-Expose-Headers", "WWW-Authenticate, MCP-Session-Id")
	if origin := httpapi.Header(r.Header, "Origin"); origin != "" {
		resp.Header.Set("Access-Control-Allow-Origin", origin)
		resp.Header.Set("Vary", "Origin")
	}
	return resp
}

// checkOrigin 對應 invalidOrigin。瀏覽器只接受同源或 ALLOWED_ORIGINS 列出的來源。
func (h handlers) checkOrigin(next httpapi.Handler) httpapi.Handler {
	return func(r *http.Request) (*httpapi.Response, error) {
		if !h.auth.OriginAllowed(r) {
			resp, err := httpapi.JSON(http.StatusForbidden, map[string]string{"error": "Request Origin is not allowed"})
			if err != nil {
				return nil, err
			}
			resp.Header.Set("Cache-Control", "no-store")
			resp.Header.Set("Vary", "Origin")
			return resp, nil
		}
		resp, err := next(r)
		if err != nil {
			return nil, err
		}
		return withCORS(r, resp), nil
	}
}

// guard 檢查來源與憑證。每個請求都重新查詢，撤銷或停用後立刻失效。
func (h handlers) guard(next func(*http.Request, *mcpauth.Credential) (*httpapi.Response, error)) httpapi.Handler {
	return h.checkOrigin(func(r *http.Request) (*httpapi.Response, error) {
		if h.d.Access != nil && h.d.Access.Ready != nil {
			if err := h.d.Access.Ready(); err != nil {
				return nil, err
			}
		}
		who, err := h.authenticate(r)
		if err != nil {
			return nil, err
		}
		if who == nil {
			return h.unauthorized(r)
		}
		return next(r, who)
	})
}

var bearer = regexp.MustCompile(`(?i)^Bearer[ \t]+([^ \t,]+)[ \t]*$`)

// authenticate 只接受 Authorization: Bearer，不看登入 Cookie。憑證無效時回傳 nil, nil。
func (h handlers) authenticate(r *http.Request) (*mcpauth.Credential, error) {
	m := bearer.FindStringSubmatch(httpapi.Header(r.Header, "Authorization"))
	if m == nil {
		return nil, nil
	}
	if !strings.HasPrefix(m[1], mcpauth.AccessTokenPrefix) {
		return h.auth.VerifyToken(r.Context(), m[1])
	}
	urls, err := h.auth.URLs(r)
	if err != nil { // 正式環境沒有設定 APP_URL 時，只有個人存取憑證可以使用
		return nil, nil
	}
	return h.auth.VerifyOAuthAccessToken(r.Context(), m[1], urls.Resource)
}

type authError struct {
	Error       string `json:"error"`
	Description string `json:"error_description"`
	Action      string `json:"action"`
}

// unauthorized 的 WWW-Authenticate 讓 AI 工具知道要去哪裡取得授權。
func (h handlers) unauthorized(r *http.Request) (*httpapi.Response, error) {
	body := authError{"authorization_required", "MCP 連線需要授權；請登入 AssetPilot 並完成授權。", "reauthorize"}
	challenge := `Bearer `
	if urls, err := h.auth.URLs(r); err == nil {
		challenge += `resource_metadata="` + urls.ProtectedResourceMetadata + `", `
	}
	challenge += `scope="` + mcpauth.OAuthScope + `"`
	if httpapi.Header(r.Header, "Authorization") != "" {
		body.Error, body.Description = "invalid_token", "MCP 授權已失效、過期或被撤銷；請重新登入 AssetPilot，並回到 AI 工具重新連線。"
		challenge += `, error="invalid_token", error_description="The access token is invalid, expired, or revoked"`
	}
	resp, err := httpapi.JSON(http.StatusUnauthorized, body)
	if err != nil {
		return nil, err
	}
	resp.Header.Set("WWW-Authenticate", challenge)
	resp.Header.Set("Cache-Control", "no-store")
	return resp, nil
}
