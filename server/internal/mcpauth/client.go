package mcpauth

import (
	"net/netip"
	"regexp"
	"slices"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

const (
	maxURLLength    = 2048
	maxRedirectURIs = 10

	authNone       = "none"
	authPrivateKey = "private_key_jwt"
	refreshGrant   = "refresh_token"
	codeGrant      = "authorization_code"
)

var (
	authMethods = []string{authNone, "client_secret_basic", "client_secret_post", authPrivateKey}
	grantTypes  = []string{codeGrant, refreshGrant}
)

// Client 對應 McpOAuthClient，是已註冊或以網址自我描述的 AI 工具。沒有值的欄位是空字串。
type Client struct {
	ID           string
	IssuedAt     int64 // 秒
	Name         string
	RedirectURIs []string
	AuthMethod   string
	GrantTypes   []string
	Scope        string
	URI          string
	LogoURI      string
	JWKSURI      string
	SigningAlg   string

	secretHash      string
	secretExpiresAt int64 // 毫秒，0 代表不會到期
}

// AllowsRedirect 回答返回網址是否已註冊。回傳 false 時絕不能轉址，只能就地顯示錯誤。
func (c *Client) AllowsRedirect(uri string) bool {
	return slices.ContainsFunc(c.RedirectURIs, func(registered string) bool { return redirectMatches(uri, registered) })
}

// validateRedirectURI 對應 validateMcpRedirectUri。
func validateRedirectURI(v any) (string, error) {
	invalid := func(message string) (string, error) { return "", fail("invalid_redirect_uri", message) }
	value, _ := v.(string)
	if value == "" || value != textx.Trim(value) || textx.Len(value) > maxURLLength {
		return invalid("redirect_uri must be a non-empty URL")
	}
	u, ok := parseURL(value)
	if !ok {
		return invalid("redirect_uri must be a valid URL")
	}
	if u.scheme != "https" && (u.scheme != "http" || !slices.Contains(loopbackHosts, u.host)) {
		return invalid("redirect_uri must use HTTPS or an HTTP(S) loopback address")
	}
	if u.credentials || strings.Contains(value, "#") {
		return invalid("redirect_uri must not contain credentials or a fragment")
	}
	return value, nil
}

// redirectMatches 對應 mcpRedirectUriMatches。
//
// 必須逐字相同。唯一的例外是 http 的本機 IP 可以換連接埠，因為桌面工具每次啟動
// 用的連接埠都不同（RFC 8252 第 7.3 節）。localhost 不適用，它可能被解析到別處。
func redirectMatches(requested, registered string) bool {
	if requested == registered {
		return true
	}
	a, ok := parseURL(requested)
	b, valid := parseURL(registered)
	return ok && valid && a.scheme == "http" && b.scheme == "http" && a.host == b.host &&
		(a.host == "127.0.0.1" || a.host == "[::1]") && !a.credentials && !b.credentials &&
		!strings.Contains(requested, "#") && !strings.Contains(registered, "#") &&
		a.path == b.path && a.search() == b.search()
}

// optionalString 對應同名函式。沒有值時回傳空字串。
func optionalString(v any, limit int) (string, error) {
	if v == nil || v == "" {
		return "", nil
	}
	value, ok := v.(string)
	if !ok {
		return "", fail("invalid_client_metadata", "Client metadata field must be a string")
	}
	if value = textx.Trim(value); value == "" || textx.Len(value) > limit {
		return "", fail("invalid_client_metadata", "Client metadata field has an invalid length")
	}
	return value, nil
}

func httpsURL(v any, field string) (string, error) {
	value, err := optionalString(v, maxURLLength)
	if err != nil || value == "" {
		return "", err
	}
	u, ok := parseURL(value)
	if !ok {
		return "", fail("invalid_client_metadata", field+" must be a valid URL")
	}
	if u.scheme != "https" || u.credentials || u.fragment != "" {
		return "", fail("invalid_client_metadata", field+" must be an HTTPS URL without credentials or a fragment")
	}
	return u.href(), nil
}

// uniqueStrings 對應 normalizeStringArray。
func uniqueStrings(v any, fallback []string, field string) ([]string, error) {
	if v == nil {
		return slices.Clone(fallback), nil
	}
	list, ok := stringList(v)
	if !ok {
		return nil, fail("invalid_client_metadata", field+" must be an array of strings")
	}
	return unique(list), nil
}

func stringList(v any) ([]string, bool) {
	items, ok := v.([]any)
	out := make([]string, len(items))
	for i, item := range items {
		s, text := item.(string)
		if !text {
			return nil, false
		}
		out[i] = s
	}
	return out, ok
}

func unique(list []string) []string {
	out := make([]string, 0, len(list))
	for _, s := range list {
		if !slices.Contains(out, s) {
			out = append(out, s)
		}
	}
	return out
}

// jsString 對應 String(v)，v 來自 JSON。
func jsString(v any) string {
	switch x := v.(type) {
	case nil:
		return "null"
	case string:
		return x
	case bool:
		if x {
			return "true"
		}
		return "false"
	case float64:
		return string(store.JSNumber(x))
	case []any:
		parts := make([]string, len(x))
		for i, item := range x {
			if item != nil {
				parts[i] = jsString(item)
			}
		}
		return strings.Join(parts, ",")
	}
	return "[object Object]"
}

// normalizeClient 對應 normalizeMcpOAuthClientMetadata(input, { allowPrivateKeyJwt: true })。
// 檢查順序和 Node 相同，有多個問題時回報第一個。
func normalizeClient(input any) (*Client, error) {
	invalid := func(message string) (*Client, error) { return nil, fail("invalid_client_metadata", message) }
	metadata, ok := input.(map[string]any)
	if !ok || metadata == nil {
		return invalid("Client metadata must be a JSON object")
	}
	uris, _ := metadata["redirect_uris"].([]any)
	if len(uris) < 1 || len(uris) > maxRedirectURIs {
		return nil, fail("invalid_redirect_uri", "redirect_uris must contain 1 to 10 entries")
	}
	c := &Client{AuthMethod: authNone}
	for _, v := range uris {
		uri, err := validateRedirectURI(v)
		if err != nil {
			return nil, err
		}
		c.RedirectURIs = append(c.RedirectURIs, uri)
	}
	c.RedirectURIs = unique(c.RedirectURIs)

	if v := metadata["token_endpoint_auth_method"]; v != nil {
		c.AuthMethod = strings.ToLower(textx.Trim(jsString(v)))
	}
	if !slices.Contains(authMethods, c.AuthMethod) {
		return invalid("Unsupported token_endpoint_auth_method; use none, client_secret_basic, client_secret_post, or private_key_jwt")
	}
	jwks, err := httpsURL(metadata["jwks_uri"], "jwks_uri")
	if err != nil {
		return nil, err
	}
	alg, err := optionalString(metadata["token_endpoint_auth_signing_alg"], 32)
	if err != nil {
		return nil, err
	}
	if c.AuthMethod == authPrivateKey {
		if jwks == "" {
			return invalid("private_key_jwt requires jwks_uri")
		}
		if alg != "" && alg != "RS256" {
			return invalid("Only RS256 private_key_jwt assertions are supported")
		}
		if v := metadata["token_endpoint_auth_methods_supported"]; v != nil {
			advertised, ok := stringList(v)
			if !ok {
				return invalid("token_endpoint_auth_methods_supported must be an array of strings")
			}
			if !slices.ContainsFunc(advertised, func(m string) bool { return strings.ToLower(textx.Trim(m)) == authPrivateKey }) {
				return invalid("Client metadata does not advertise private_key_jwt support")
			}
		}
		c.JWKSURI, c.SigningAlg = jwks, "RS256"
	}

	if c.GrantTypes, err = uniqueStrings(metadata["grant_types"], grantTypes, "grant_types"); err != nil {
		return nil, err
	}
	unknown := func(grant string) bool { return !slices.Contains(grantTypes, grant) }
	if !slices.Contains(c.GrantTypes, codeGrant) || slices.ContainsFunc(c.GrantTypes, unknown) {
		return invalid("grant_types may only contain authorization_code and refresh_token")
	}
	responses, err := uniqueStrings(metadata["response_types"], []string{"code"}, "response_types")
	if err != nil {
		return nil, err
	}
	if len(responses) != 1 || responses[0] != "code" {
		return invalid("response_types must contain only code")
	}
	scope := OAuthScope
	if v := metadata["scope"]; v != nil {
		scope = jsString(v)
	}
	scopes, err := parseScopes(scope)
	if err != nil {
		return nil, err
	}
	c.Scope = strings.Join(scopes, " ")
	if c.Name, err = optionalString(metadata["client_name"], 100); err != nil {
		return nil, err
	}
	if c.Name == "" {
		c.Name = "MCP Client"
	}
	if c.URI, err = httpsURL(metadata["client_uri"], "client_uri"); err != nil {
		return nil, err
	}
	if c.LogoURI, err = httpsURL(metadata["logo_uri"], "logo_uri"); err != nil {
		return nil, err
	}
	return c, nil
}

var (
	urlAuthority = regexp.MustCompile(`(?i)^https://[^/]+`)
	dotSegment   = regexp.MustCompile(`(?:^|/)\.{1,2}(?:/|$)`)
)

// isMetadataURL 對應 isClientIdMetadataDocumentUrl：client_id 本身是否為描述檔的網址。
func isMetadataURL(clientID string) bool {
	if clientID == "" || textx.Len(clientID) > maxURLLength || strings.ContainsAny(clientID, "?#") ||
		dotSegment.MatchString(urlAuthority.ReplaceAllString(clientID, "")) {
		return false
	}
	u, ok := parseURL(clientID)
	if !ok || u.scheme != "https" || u.credentials || u.path == "/" {
		return false
	}
	_, err := netip.ParseAddr(strings.Trim(u.host, "[]"))
	return err != nil
}

// validateMetadataDocument 對應 validateClientIdMetadataDocument。
func validateMetadataDocument(clientID string, input any) (*Client, error) {
	invalid := func(message string) (*Client, error) { return nil, fail("invalid_client", message) }
	if !isMetadataURL(clientID) {
		return invalid("Client ID metadata document URL is invalid")
	}
	document, ok := input.(map[string]any)
	if !ok || document == nil {
		return invalid("Client ID metadata document must be a JSON object")
	}
	if document["client_id"] != any(clientID) {
		return invalid("Client ID metadata document client_id does not match its URL")
	}
	if name, _ := document["client_name"].(string); textx.Trim(name) == "" {
		return invalid("Client ID metadata document must include client_name")
	}
	_, secret := document["client_secret"]
	_, expiry := document["client_secret_expires_at"]
	if secret || expiry {
		return invalid("Client ID metadata documents must not contain shared client secrets")
	}
	c, err := normalizeClient(document)
	if err != nil {
		return invalid(err.Error())
	}
	if c.AuthMethod != authNone && c.AuthMethod != authPrivateKey {
		return invalid("Client ID metadata documents must use token_endpoint_auth_method=none; confidential clients must use DCR")
	}
	c.ID = clientID
	return c, nil
}

// isPublicIP 對應 isPublicMetadataIp，擋下內網、本機與保留的位址。
func isPublicIP(address string) bool {
	ip, err := netip.ParseAddr(address)
	if err != nil {
		return false
	}
	if !ip.Is4() {
		return ip.Zone() == "" && globalIPv6.Contains(ip) && !documentationIPv6.Contains(ip) && !sixToFour.Contains(ip)
	}
	return !slices.ContainsFunc(reservedIPv4, func(p netip.Prefix) bool { return p.Contains(ip) })
}

var (
	globalIPv6        = netip.MustParsePrefix("2000::/3")
	documentationIPv6 = netip.MustParsePrefix("2001:db8::/32")
	sixToFour         = netip.MustParsePrefix("2002::/16") // 裡面藏著 IPv4，可能繞回內網
	reservedIPv4      = prefixes("0.0.0.0/8", "10.0.0.0/8", "127.0.0.0/8", "100.64.0.0/10", "169.254.0.0/16", "172.16.0.0/12",
		"192.0.0.0/24", "192.0.2.0/24", "192.168.0.0/16", "198.18.0.0/15", "198.51.100.0/24", "203.0.113.0/24", "224.0.0.0/3")
)

func prefixes(list ...string) []netip.Prefix {
	out := make([]netip.Prefix, len(list))
	for i, s := range list {
		out[i] = netip.MustParsePrefix(s)
	}
	return out
}
