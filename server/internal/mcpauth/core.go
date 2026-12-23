package mcpauth

import (
	"crypto/sha256"
	"crypto/subtle"
	"encoding/base64"
	"errors"
	"net/http"
	"net/netip"
	"regexp"
	"slices"
	"strings"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

const (
	codeTTL    = 5 * time.Minute
	accessTTL  = time.Hour
	refreshTTL = 30 * 24 * time.Hour
)

// Error 對應 McpOAuthError。Code 是 OAuth 規格的錯誤代碼，Message 會原樣送給用戶端。
type Error struct {
	Code    string
	Message string
	Status  int
}

func (e *Error) Error() string { return e.Message }

func fail(code, message string) error { return &Error{code, message, http.StatusBadRequest} }

// denied 是用戶端身分不符，回 401。
func denied(message string) error {
	return &Error{"invalid_client", message, http.StatusUnauthorized}
}

type errorBody struct {
	Error       string `json:"error"`
	Description string `json:"error_description"`
}

// describe 對應 oauthErrorBody。非預期的錯誤不透露細節。
func describe(err error) (body errorBody, status int) {
	if known, ok := errors.AsType[*Error](err); ok {
		return errorBody{known.Code, known.Message}, known.Status
	}
	return errorBody{"server_error", "Internal Server Error"}, http.StatusInternalServerError
}

var (
	pkceVerifier  = regexp.MustCompile(`^[A-Za-z0-9\-._~]{43,128}$`)
	pkceChallenge = regexp.MustCompile(`^[A-Za-z0-9_-]{43}$`)
	loopbackHosts = []string{"localhost", "127.0.0.1", "[::1]"}
)

// parseScopes 對應 parseMcpOAuthScopes。沒有填時使用預設範圍。
func parseScopes(raw string) ([]string, error) {
	if raw == "" {
		return []string{OAuthScope}, nil
	}
	scopes := strings.FieldsFunc(raw, textx.IsSpace)
	if len(scopes) == 0 || slices.ContainsFunc(scopes, func(s string) bool { return s != OAuthScope }) {
		return nil, fail("invalid_scope", "Only the "+OAuthScope+" scope is supported")
	}
	return scopes[:1], nil
}

// validateChallenge 對應 validatePkceChallenge，只接受 S256。
func validateChallenge(challenge, method string) error {
	if method != "S256" {
		return fail("invalid_request", "code_challenge_method must be S256")
	}
	if !pkceChallenge.MatchString(challenge) {
		return fail("invalid_request", "code_challenge must be a valid S256 PKCE challenge")
	}
	return nil
}

// verifyPKCE 對應 verifyPkce。
func verifyPKCE(verifier, challenge string) (bool, error) {
	if !pkceVerifier.MatchString(verifier) {
		return false, fail("invalid_grant", "code_verifier is invalid")
	}
	sum := sha256.Sum256([]byte(verifier))
	actual := base64.RawURLEncoding.EncodeToString(sum[:])
	return subtle.ConstantTimeCompare([]byte(actual), []byte(challenge)) == 1, nil
}

// validateResource 對應 validateMcpResource。通過後一律使用 expected，不採用用戶端的寫法。
func validateResource(resource, expected string) error {
	got, ok := parseURL(resource)
	want, valid := parseURL(expected)
	if !ok || !valid {
		return fail("invalid_request", "resource must be an absolute URI")
	}
	if got.fragment != "" {
		return fail("invalid_request", "resource must not contain a fragment")
	}
	if got.scheme != want.scheme || got.hostPort() != want.hostPort() || got.path != want.path || got.search() != want.search() {
		return fail("invalid_request", "resource must match the canonical MCP server URI")
	}
	return nil
}

// originAllowed 對應 isMcpHttpOriginAllowed。configured 是 ALLOWED_ORIGINS。
func originAllowed(origin, serverOrigin, configured string) bool {
	if origin == "" {
		return true
	}
	exact := func(value string) bool {
		u, ok := parseURL(value)
		return ok && !u.credentials && value == u.origin()
	}
	if !exact(origin) {
		return false
	}
	if server, ok := parseURL(serverOrigin); ok && origin == server.origin() {
		return true
	}
	for candidate := range strings.SplitSeq(configured, ",") {
		if candidate = textx.Trim(candidate); candidate == origin && exact(candidate) {
			return true
		}
	}
	return false
}

// resolveOrigin 對應 resolveMcpOAuthOrigin。fallback 只在非正式環境且沒有設定 APP_URL 時使用。
func resolveOrigin(appURL, fallback string, production bool) (string, error) {
	invalid := func(message string) error { return &Error{"server_error", message, http.StatusInternalServerError} }
	candidate := textx.Trim(appURL)
	if candidate == "" && !production {
		candidate = fallback
	}
	if candidate == "" {
		return "", invalid("APP_URL is required to enable MCP OAuth in production")
	}
	u, ok := parseURL(candidate)
	if !ok {
		return "", invalid("APP_URL must be a valid absolute URL")
	}
	if u.scheme != "https" && (production || u.scheme != "http" || !slices.Contains(loopbackHosts, u.host)) {
		return "", invalid("MCP OAuth requires an HTTPS APP_URL (HTTP is allowed only for local development)")
	}
	return u.origin(), nil
}

func newURLs(origin string) URLs {
	return URLs{
		Origin:                      origin,
		Issuer:                      origin,
		Resource:                    origin + "/api/mcp",
		ProtectedResourceMetadata:   origin + "/.well-known/oauth-protected-resource/api/mcp",
		AuthorizationServerMetadata: origin + "/.well-known/oauth-authorization-server",
		AuthorizationEndpoint:       origin + "/oauth/authorize",
		TokenEndpoint:               origin + "/api/oauth/token",
		RegistrationEndpoint:        origin + "/api/oauth/register",
		RevocationEndpoint:          origin + "/api/oauth/revoke",
	}
}

// URLs 對應 getMcpOAuthUrls({ headers, requestOrigin })。
// 正式環境沒有設定 https 的 APP_URL 時回傳錯誤。
func (s *Service) URLs(r *http.Request) (URLs, error) {
	scheme, host := httpapi.Header(r.Header, "X-Forwarded-Proto"), httpapi.Header(r.Header, "X-Forwarded-Host")
	if scheme == "" {
		scheme = "http"
	}
	if host == "" {
		host = textx.FromLatin1(r.Host)
	}
	fallback := selfOrigin(s.d.Env, r)
	if host != "" {
		fallback = scheme + "://" + host
	}
	origin, err := resolveOrigin(s.d.Env.Get("APP_URL"), fallback, s.d.Env.Production())
	if err != nil {
		return URLs{}, err
	}
	return newURLs(origin), nil
}

// OriginAllowed 對應 app/api/mcp/route.ts 的 invalidOrigin 檢查，已包含 isMcpHttpOriginAllowed：
// 沒有 Origin 標頭的原生用戶端放行，瀏覽器只接受同源或 ALLOWED_ORIGINS 列出的來源。
// 沒有設定 APP_URL 時改用伺服器自己的位址比對。
func (s *Service) OriginAllowed(r *http.Request) bool {
	server := selfOrigin(s.d.Env, r)
	if urls, err := s.URLs(r); err == nil {
		server = urls.Origin
	}
	return originAllowed(httpapi.Header(r.Header, "Origin"), server, s.d.Env.Get("ALLOWED_ORIGINS"))
}

// selfOrigin 對應 request.nextUrl.origin，是伺服器自己的監聽位址，本機位址都寫成 localhost。
func selfOrigin(env config.Env, r *http.Request) string {
	scheme, host, port := "http", env.Get("HOSTNAME"), env.Get("PORT")
	if strings.Contains(httpapi.Header(r.Header, "X-Forwarded-Proto"), "https") {
		scheme = "https"
	}
	if strings.Contains(host, ":") && !strings.HasPrefix(host, "[") {
		host = "[" + host + "]"
	}
	if addr, err := netip.ParseAddr(strings.Trim(host, "[]")); host == "" || err == nil && addr.IsLoopback() {
		host = "localhost"
	}
	if port == "" {
		port = "3000"
	}
	return scheme + "://" + host + ":" + port
}

type protectedResource struct {
	Resource               string   `json:"resource"`
	AuthorizationServers   []string `json:"authorization_servers"`
	ScopesSupported        []string `json:"scopes_supported"`
	BearerMethodsSupported []string `json:"bearer_methods_supported"`
	ResourceName           string   `json:"resource_name"`
	ResourceDocumentation  string   `json:"resource_documentation"`
}

// protectedResourceMetadata 對應 createMcpProtectedResourceMetadata。
func protectedResourceMetadata(urls URLs) protectedResource {
	return protectedResource{
		Resource: urls.Resource, AuthorizationServers: []string{urls.Issuer}, ScopesSupported: []string{OAuthScope},
		BearerMethodsSupported: []string{"header"}, ResourceName: "AssetPilot MCP", ResourceDocumentation: urls.Origin + "/mcp",
	}
}

type authorizationServer struct {
	Issuer                string   `json:"issuer"`
	AuthorizationEndpoint string   `json:"authorization_endpoint"`
	TokenEndpoint         string   `json:"token_endpoint"`
	RegistrationEndpoint  string   `json:"registration_endpoint"`
	RevocationEndpoint    string   `json:"revocation_endpoint"`
	Scopes                []string `json:"scopes_supported"`
	ResponseTypes         []string `json:"response_types_supported"`
	ResponseModes         []string `json:"response_modes_supported"`
	GrantTypes            []string `json:"grant_types_supported"`
	TokenAuthMethods      []string `json:"token_endpoint_auth_methods_supported"`
	RevocationAuthMethods []string `json:"revocation_endpoint_auth_methods_supported"`
	ChallengeMethods      []string `json:"code_challenge_methods_supported"`
	ClientIDMetadata      bool     `json:"client_id_metadata_document_supported"`
	Documentation         string   `json:"service_documentation"`
}

// authorizationServerMetadata 對應 createMcpAuthorizationServerMetadata。
func authorizationServerMetadata(urls URLs) authorizationServer {
	return authorizationServer{
		Issuer: urls.Issuer, AuthorizationEndpoint: urls.AuthorizationEndpoint, TokenEndpoint: urls.TokenEndpoint,
		RegistrationEndpoint: urls.RegistrationEndpoint, RevocationEndpoint: urls.RevocationEndpoint,
		Scopes: []string{OAuthScope}, ResponseTypes: []string{"code"}, ResponseModes: []string{"query"}, GrantTypes: grantTypes,
		TokenAuthMethods: authMethods, RevocationAuthMethods: authMethods, ChallengeMethods: []string{"S256"},
		ClientIDMetadata: true, Documentation: urls.Origin + "/mcp",
	}
}
