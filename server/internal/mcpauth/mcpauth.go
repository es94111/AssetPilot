// Package mcpauth 管理 AI 工具連進 MCP 用的兩種憑證，對應 lib/mcpAuth.ts、lib/mcpOAuth.ts、
// lib/mcpOAuthCore.ts 與 lib/mcpOAuthMetadata.ts：
//
//   - 個人存取憑證（ap_mcp_…），由使用者在設定頁建立後自己貼到 AI 工具。
//   - OAuth 連線（ap_mcp_oauth_…），由 AI 工具導到授權頁取得。
//
// 權杖、授權碼與用戶端密鑰都只存 SHA-256，原文只在核發時回傳一次，不能寫進紀錄。
//
// MCP 端點這樣驗證：
//
//	auth := mcpauth.From(d)
//	urls, err := auth.URLs(r)                          // 正式環境沒有設定 APP_URL 時回傳錯誤，但個人存取憑證仍可使用
//	who, err := auth.VerifyToken(ctx, token)           // who 為 nil 代表憑證無效
//	who, err := auth.VerifyOAuthAccessToken(ctx, token, urls.Resource)
package mcpauth

import (
	"context"
	"errors"
	"net/http"

	"github.com/es94111/AssetPilot/server/internal/core"
)

// OAuthScope 對應 MCP_OAUTH_SCOPE，是目前唯一支援的範圍。
const OAuthScope = "mcp:read"

// AccessTokenPrefix 是 OAuth 權杖的開頭。其餘一律當成個人存取憑證驗證。
const AccessTokenPrefix = "ap_mcp_oauth_access_"

// Credential 對應 VerifyMcpTokenResult，是通過驗證的憑證。
type Credential struct {
	// ID 對應 credentialId。OAuth 連線是 "oauth:" 加上權杖家族的識別碼，換發後不變。
	ID              string
	UserID          string
	Name            string
	AllowCreate     bool
	AllowUpdateNote bool
}

// URLs 對應 getMcpOAuthUrls 的結果。
type URLs struct {
	Origin                      string
	Issuer                      string
	Resource                    string // MCP 端點本身，OAuth 權杖只能用在這裡
	ProtectedResourceMetadata   string
	AuthorizationServerMetadata string
	AuthorizationEndpoint       string
	TokenEndpoint               string
	RegistrationEndpoint        string
	RevocationEndpoint          string
}

// Service 整個程式共用一份，請用 From 取得。
type Service struct{ d *core.Deps }

func From(d *core.Deps) *Service { return core.Shared(d, New) }

func New(d *core.Deps) *Service { return &Service{d: d} }

var errPending = errors.New("尚未完成")

// VerifyToken 對應 verifyMcpToken，並更新最後使用時間。
// 憑證不存在、已撤銷、已到期或帳號停用時回傳 nil, nil；error 只代表資料庫出錯。
func (s *Service) VerifyToken(ctx context.Context, plaintext string) (*Credential, error) {
	return nil, errPending
}

// VerifyOAuthAccessToken 對應 verifyMcpOAuthAccessToken，回傳方式與 VerifyToken 相同。
// resource 是 URLs 的 Resource，發給其他網址的權杖不能用。
func (s *Service) VerifyOAuthAccessToken(ctx context.Context, token, resource string) (*Credential, error) {
	return nil, errPending
}

// URLs 對應 getMcpOAuthUrls({ headers, requestOrigin })。
// 正式環境沒有設定 https 的 APP_URL 時回傳錯誤。
func (s *Service) URLs(r *http.Request) (URLs, error) { return URLs{}, errPending }

// OriginAllowed 對應 app/api/mcp/route.ts 的 invalidOrigin 檢查，已包含 isMcpHttpOriginAllowed：
// 沒有 Origin 標頭的原生用戶端放行，瀏覽器只接受同源或 ALLOWED_ORIGINS 列出的來源。
// 沒有設定 APP_URL 時改用伺服器自己的位址比對。
func (s *Service) OriginAllowed(r *http.Request) bool { return false }
