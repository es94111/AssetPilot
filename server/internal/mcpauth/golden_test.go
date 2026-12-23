package mcpauth

import (
	"encoding/json/jsontext"
	"encoding/json/v2"
	"net/http/httptest"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/golden"
)

// answer 是 Node 的結果：成功時有 Out，失敗時有錯誤文字、代碼與狀態碼。
type answer struct {
	Out    jsontext.Value
	Error  string
	Code   string
	Status int
}

// check 比對 Go 的結果，got 會先轉成 JSON。回傳 false 代表已經回報差異。
func (a answer) check(t *testing.T, what string, input, got any, err error) {
	t.Helper()
	if err != nil {
		if body, status := describe(err); a.Error != body.Description || a.Code != body.Error || a.Status != status {
			t.Errorf("%s %#v 得到 %d %s %q，應為 %d %s %q", what, input, status, body.Error, body.Description, a.Status, a.Code, a.Error)
		}
		return
	}
	if a.Error != "" {
		t.Errorf("%s %#v 應該拒絕：%s", what, input, a.Error)
		return
	}
	var want, have any
	b, err := json.Marshal(got)
	if err != nil || json.Unmarshal(b, &have) != nil || json.Unmarshal(a.Out, &want) != nil {
		t.Fatalf("%s 的結果無法轉成 JSON：%v %s", what, err, a.Out)
	}
	if !reflect.DeepEqual(have, want) {
		t.Errorf("%s %#v 得到 %s，應為 %s", what, input, b, a.Out)
	}
}

func TestRedirectURIs(t *testing.T) {
	for _, c := range golden.Load[struct {
		URI        any
		Registered any
		State      string
		Valid      answer
		Matches    bool
		Href       *string
	}](t, "mcp-redirect-uri") {
		got, err := validateRedirectURI(c.URI)
		c.Valid.check(t, "返回網址", c.URI, got, err)
		uri, ok := c.URI.(string)
		registered, _ := c.Registered.(string)
		if !ok {
			continue
		}
		if got := redirectMatches(uri, registered); got != c.Matches {
			t.Errorf("%q 與註冊的 %q 相符：%v，應為 %v", uri, registered, got, c.Matches)
		}
		if err != nil && c.Href == nil {
			continue
		}
		href, err := RedirectURL(uri, Result{Code: "ap_x-_1", State: c.State, Issuer: "https://asset.example"})
		if err != nil || c.Href == nil || href != *c.Href {
			t.Errorf("%q 導回 %q %v，應為 %v", uri, href, err, value(c.Href))
		}
	}
}

func clientJSON(c *Client) any {
	if c == nil {
		return nil
	}
	out := map[string]any{
		"redirect_uris": c.RedirectURIs, "token_endpoint_auth_method": c.AuthMethod, "grant_types": c.GrantTypes,
		"response_types": []string{"code"}, "client_name": c.Name, "scope": c.Scope,
	}
	for name, v := range map[string]string{
		"client_id": c.ID, "client_uri": c.URI, "logo_uri": c.LogoURI, "jwks_uri": c.JWKSURI, "token_endpoint_auth_signing_alg": c.SigningAlg,
	} {
		if v != "" {
			out[name] = v
		}
	}
	return out
}

func TestClientMetadata(t *testing.T) {
	accepted := 0
	for _, c := range golden.Load[struct {
		Input, Document       any
		Registered, Described answer
	}](t, "mcp-client-metadata") {
		client, err := normalizeClient(c.Input)
		if err == nil {
			accepted++
		}
		c.Registered.check(t, "註冊", c.Input, clientJSON(client), err)
		client, err = validateMetadataDocument("https://client.example/oauth/client.json", c.Document)
		c.Described.check(t, "描述檔", c.Document, clientJSON(client), err)
	}
	if accepted < 200 {
		t.Errorf("只有 %d 筆通過，測不到成功的內容", accepted)
	}
}

func TestURLs(t *testing.T) {
	for _, c := range golden.Load[struct {
		AppURL, ForwardedHost, Host, Proto string
		Production                         bool
		answer
	}](t, "mcp-origin") {
		env := map[string]string{"APP_URL": c.AppURL, "NODE_ENV": "test"}
		if c.Production {
			env["NODE_ENV"] = "production"
		}
		r := httptest.NewRequest("GET", "/.well-known/oauth-authorization-server", nil)
		r.Host = c.Host
		for name, v := range map[string]string{"X-Forwarded-Host": c.ForwardedHost, "X-Forwarded-Proto": c.Proto} {
			if v != "" {
				r.Header.Set(name, v)
			}
		}
		d := &core.Deps{Env: config.FromMap(env), Now: time.Now}
		if strings.Contains(c.Proto, "https") && c.Host == "" && c.ForwardedHost == "" {
			continue // 標準答案固定用 http://localhost:3000 當作 request.nextUrl.origin
		}
		urls, err := New(d).URLs(r)
		c.check(t, "網址", env, map[string]string{
			"origin": urls.Origin, "issuer": urls.Issuer, "resource": urls.Resource, "protectedResourceMetadata": urls.ProtectedResourceMetadata,
			"authorizationServerMetadata": urls.AuthorizationServerMetadata, "authorizationEndpoint": urls.AuthorizationEndpoint,
			"tokenEndpoint": urls.TokenEndpoint, "registrationEndpoint": urls.RegistrationEndpoint, "revocationEndpoint": urls.RevocationEndpoint,
		}, err)
	}
}

func TestChecks(t *testing.T) {
	for _, c := range golden.Load[struct {
		Origin, Allowed   string
		OriginAllowed     bool
		Resource          string
		ResourceResult    answer
		ID                string
		IsDocument        bool
		Scope             string
		ScopeResult       answer
		IP                string
		IsPublic          bool
		Method, Challenge string
		ChallengeResult   answer
		Verifier          string
		Derived           answer
	}](t, "mcp-checks") {
		if got := originAllowed(c.Origin, "https://asset.example", c.Allowed); got != c.OriginAllowed {
			t.Errorf("來源 %q（允許 %q）得到 %v", c.Origin, c.Allowed, got)
		}
		const expected = "https://asset.example/api/mcp"
		c.ResourceResult.check(t, "資源", c.Resource, expected, validateResource(c.Resource, expected))
		if got := isMetadataURL(c.ID); got != c.IsDocument {
			t.Errorf("%q 是描述檔網址：%v", c.ID, got)
		}
		scopes, err := parseScopes(c.Scope)
		c.ScopeResult.check(t, "範圍", c.Scope, scopes, err)
		if got := isPublicIP(c.IP); got != c.IsPublic {
			t.Errorf("%q 是公開位址：%v", c.IP, got)
		}
		c.ChallengeResult.check(t, "挑戰碼", c.Challenge, c.Challenge, validateChallenge(c.Challenge, c.Method))
		var derived string
		_ = json.Unmarshal(c.Derived.Out, &derived)
		ok, err := verifyPKCE(c.Verifier, derived)
		if c.Derived.Error != "" {
			c.Derived.check(t, "驗證碼", c.Verifier, nil, err)
		} else if other, _ := verifyPKCE(c.Verifier, derived[:42]+"!"); !ok || other || err != nil {
			t.Errorf("驗證碼 %q 得到 %v %v %v", c.Verifier, ok, other, err)
		}
	}
}

func TestClientCredentials(t *testing.T) {
	for _, c := range golden.Load[struct {
		Header, ID, Secret, Type, Assertion string
		answer
	}](t, "mcp-client-credentials") {
		got, err := parseCredentials(c.Header, clientCredentials{clientID: c.ID, secret: c.Secret, assertionType: c.Type, assertion: c.Assertion})
		out := map[string]string{"clientId": got.clientID, "source": []string{"none", "basic", "post", "private_key_jwt"}[got.source]}
		for name, v := range map[string]string{"clientSecret": got.secret, "clientAssertionType": got.assertionType, "clientAssertion": got.assertion} {
			if v != "" {
				out[name] = v
			}
		}
		c.check(t, "用戶端身分", c.Header, out, err)
	}
}

func TestClientAssertion(t *testing.T) {
	seen := map[string]int{}
	for _, c := range golden.Load[struct {
		Claims    jsontext.Value `json:"claims"`
		Header    jsontext.Value `json:"header"`
		Assertion string         `json:"$assertion"`
		JWKS      []any          `json:"$jwks"`
		Client    string         `json:"client"`
		Audience  string         `json:"audience"`
		Now       int64          `json:"now"`
		answer
	}](t, "mcp-client-assertion") {
		claims, err := verifyAssertion(c.Assertion, c.Client, c.Audience, c.JWKS, time.UnixMilli(c.Now))
		c.check(t, "簽章", string(c.Header)+string(c.Claims), map[string]any{"jti": claims.jti, "exp": claims.expiresAt}, err)
		seen[c.Error]++
	}
	if len(seen) < 16 || seen[""] < 500 {
		t.Errorf("案例沒有涵蓋所有拒絕原因：%v", seen)
	}
}

func TestOpaqueValues(t *testing.T) {
	for range 200 {
		v := opaque(codePrefix)
		if !isOpaque(v, codePrefix) || isOpaque(v, AccessTokenPrefix) || isOpaque(v+"A", codePrefix) || isOpaque(v[:len(v)-1]+"B", codePrefix) {
			t.Fatalf("格式判斷錯誤，長度 %d", len(v))
		}
	}
}
