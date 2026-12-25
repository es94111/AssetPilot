package mcpauth

import (
	"encoding/json"
	"errors"
	"html"
	"io"
	"mime"
	"mime/multipart"
	"net/http"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/obs"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

const maxRegistration = 16 << 10

// RegisterOAuth 登記 oauth 群組。這些端點給 AI 工具呼叫，除了 authorize 都不需要登入。
func RegisterOAuth(rt *httpapi.Router, d *core.Deps) {
	h := oauthHandlers{d, From(d)}
	discovery := cors{"Access-Control-Allow-Headers": "MCP-Protocol-Version", "Access-Control-Allow-Methods": "GET, OPTIONS"}
	for path, document := range map[string]func(URLs) any{
		"/.well-known/oauth-authorization-server":       func(u URLs) any { return authorizationServerMetadata(u) },
		"/.well-known/oauth-protected-resource":         func(u URLs) any { return protectedResourceMetadata(u) },
		"/.well-known/oauth-protected-resource/api/mcp": func(u URLs) any { return protectedResourceMetadata(u) },
	} {
		rt.API("oauth", "GET "+path, h.metadata(document))
		rt.API("oauth", "OPTIONS "+path, discovery.preflight)
	}
	rt.API("oauth", "POST /api/oauth/authorize", d.Access.User(h.authorize))
	for _, e := range []struct {
		path    string
		handler httpapi.Handler
		headers cors
	}{
		{"/api/oauth/register", h.register, registerCORS},
		{"/api/oauth/token", h.token, tokenCORS},
		{"/api/oauth/revoke", h.revoke, revokeCORS},
	} {
		rt.API("oauth", "POST "+e.path, h.withCORS(e.headers, e.handler))
		rt.API("oauth", "OPTIONS "+e.path, e.headers.preflight)
	}
}

// cors 是附在回應上的標頭，網頁版的 AI 工具要有這些標頭才讀得到內容。
// 這些端點不看 Cookie，所以可以開放給所有來源。
type cors map[string]string

const postOnly, noStore = "POST, OPTIONS", "no-store"

var (
	registerCORS = cors{"Access-Control-Allow-Headers": "Content-Type", "Access-Control-Allow-Methods": postOnly, "Cache-Control": noStore}
	revokeCORS   = cors{"Access-Control-Allow-Headers": "Authorization, Content-Type", "Access-Control-Allow-Methods": postOnly, "Cache-Control": noStore}
	tokenCORS    = cors{"Access-Control-Allow-Headers": "Authorization, Content-Type", "Access-Control-Allow-Methods": postOnly, "Cache-Control": noStore, "Pragma": "no-cache"}
)

func (c cors) apply(resp *httpapi.Response) *httpapi.Response {
	resp.Header.Set("Access-Control-Allow-Origin", "*")
	for name, value := range c {
		resp.Header.Set(name, value)
	}
	return resp
}

func (c cors) preflight(*http.Request) (*httpapi.Response, error) {
	return c.apply(httpapi.Empty(http.StatusNoContent)), nil
}

type oauthHandlers struct {
	d *core.Deps
	s *Service
}

func (h oauthHandlers) metadata(document func(URLs) any) httpapi.Handler {
	return func(r *http.Request) (*httpapi.Response, error) {
		urls, err := h.s.URLs(r)
		if err != nil {
			return nil, err
		}
		resp, err := httpapi.JSON(http.StatusOK, document(urls))
		if err != nil {
			return nil, err
		}
		resp.Header.Set("Access-Control-Allow-Origin", "*")
		resp.Header.Set("Cache-Control", "public, max-age=3600")
		return resp, nil
	}
}

// errorResponse 用 OAuth 規格的格式回應錯誤。
func (h oauthHandlers) errorResponse(r *http.Request, err error) (*httpapi.Response, error) {
	h.report(r, err)
	body, status := describe(err)
	return httpapi.JSON(status, body)
}

// report 留下非預期錯誤的紀錄。這些錯誤由這裡轉成 server_error，外層看不到。
func (h oauthHandlers) report(r *http.Request, err error) {
	if known, ok := errors.AsType[*Error](err); ok && known.Status < http.StatusInternalServerError || r.Context().Err() != nil {
		return
	}
	if store.IsUnavailable(err) {
		h.d.Log.Warn("資料庫無法連線", "method", r.Method, "path", r.URL.Path, "err", err)
		return
	}
	h.d.Log.Error("MCP 授權處理失敗", "method", r.Method, "path", r.URL.Path, "err", err)
	obs.Capture(r, err)
}

func (h oauthHandlers) withCORS(headers cors, next httpapi.Handler) httpapi.Handler {
	return func(r *http.Request) (*httpapi.Response, error) {
		resp, err := httpapi.Call(next, r)
		if err != nil {
			if resp, err = h.errorResponse(r, err); err != nil {
				return nil, err
			}
		}
		return headers.apply(resp), nil
	}
}

func hasContentType(r *http.Request, want string) bool {
	if len(r.Header.Values("Content-Type")) != 1 {
		return false
	}
	kind, _, err := mime.ParseMediaType(httpapi.Header(r.Header, "Content-Type"))
	return err == nil && kind == want
}

// readText 對應 request.text()。大小由 httpapi.Router 限制。
func readText(r *http.Request) (string, error) {
	b, err := io.ReadAll(r.Body)
	return strings.ToValidUTF8(strings.TrimPrefix(string(b), "\ufeff"), "\uFFFD"), err
}

func (h oauthHandlers) register(r *http.Request) (*httpapi.Response, error) {
	if !hasContentType(r, "application/json") {
		return nil, fail("invalid_client_metadata", "Content-Type must be application/json")
	}
	raw, err := readText(r)
	if err != nil {
		return nil, err
	}
	if len(raw) > maxRegistration {
		return nil, fail("invalid_client_metadata", "Client registration request is too large")
	}
	var metadata any // 用第 1 版 encoding/json，重複欄位和 JavaScript 一樣以最後一個為準
	if json.Unmarshal([]byte(raw), &metadata) != nil {
		return nil, fail("invalid_client_metadata", "Request body must be valid JSON")
	}
	client, err := h.s.register(r.Context(), metadata)
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusCreated, client)
}

// formBody 是 application/x-www-form-urlencoded 的內容。
type formBody map[string][]string

// readForm 讀取表單，names 列出的欄位出現兩次就拒絕，避免前後元件各自採用不同的值。
func readForm(r *http.Request, names ...string) (formBody, error) {
	if !hasContentType(r, "application/x-www-form-urlencoded") {
		return nil, fail("invalid_request", "Content-Type must be application/x-www-form-urlencoded")
	}
	raw, err := readText(r)
	if err != nil {
		return nil, err
	}
	form := formBody{}
	for _, p := range parseForm(strings.TrimPrefix(raw, "?")) { // URLSearchParams 會去掉開頭的問號
		form[p.name] = append(form[p.name], p.value)
	}
	for _, name := range names {
		if len(form[name]) > 1 {
			return nil, fail("invalid_request", name+" must not be repeated")
		}
	}
	return form, nil
}

func (f formBody) get(name string) string {
	if len(f[name]) == 0 {
		return ""
	}
	return f[name][0]
}

func (f formBody) required(name string) (string, error) {
	if v := f.get(name); v != "" {
		return v, nil
	}
	return "", fail("invalid_request", name+" is required")
}

func (f formBody) credentials(r *http.Request) (clientCredentials, error) {
	if len(r.Header.Values("Authorization")) > 1 {
		return clientCredentials{}, denied("Conflicting client authentication methods")
	}
	return parseCredentials(httpapi.Header(r.Header, "Authorization"), clientCredentials{
		clientID: f.get("client_id"), secret: f.get("client_secret"),
		assertionType: f.get("client_assertion_type"), assertion: f.get("client_assertion"),
	})
}

// client 找出並驗證發出請求的 AI 工具。
func (h oauthHandlers) client(r *http.Request, cred clientCredentials, audience string) (*Client, error) {
	client, err := h.s.Client(r.Context(), cred.clientID)
	if err != nil {
		return nil, err
	}
	if client == nil {
		return nil, denied("Unknown client_id")
	}
	if ok, err := h.s.authenticate(r.Context(), client, cred, audience); err != nil {
		return nil, err
	} else if !ok {
		return nil, denied("Client authentication failed")
	}
	return client, nil
}

func (h oauthHandlers) token(r *http.Request) (*httpapi.Response, error) {
	tokens, err := h.grant(r)
	if err == nil {
		return httpapi.JSON(http.StatusOK, tokens)
	}
	resp, failed := h.errorResponse(r, err)
	if failed != nil {
		return nil, failed
	}
	if known, ok := errors.AsType[*Error](err); ok && known.Status == http.StatusUnauthorized && known.Code == "invalid_client" {
		resp.Header.Set("WWW-Authenticate", `Basic realm="AssetPilot MCP OAuth"`)
	}
	return resp, nil
}

func (h oauthHandlers) grant(r *http.Request) (*tokenResponse, error) {
	form, err := readForm(r, "client_id", "client_secret", "client_assertion_type", "client_assertion", "grant_type",
		"code", "code_verifier", "redirect_uri", "refresh_token", "scope", "resource")
	if err != nil {
		return nil, err
	}
	urls, err := h.s.URLs(r)
	if err != nil {
		return nil, err
	}
	cred, err := form.credentials(r)
	if err != nil {
		return nil, err
	}
	client, err := h.client(r, cred, urls.TokenEndpoint)
	if err != nil {
		return nil, err
	}
	kind, err := form.required("grant_type")
	if err != nil {
		return nil, err
	}
	switch kind {
	case codeGrant:
		var in codeExchange
		for _, field := range []struct {
			name string
			to   *string
		}{{"code", &in.code}, {"code_verifier", &in.verifier}, {"redirect_uri", &in.redirectURI}, {"resource", &in.resource}} {
			if *field.to, err = form.required(field.name); err != nil {
				return nil, err
			}
		}
		return h.s.exchangeCode(r.Context(), client, in, urls.Resource)
	case refreshGrant:
		token, err := form.required("refresh_token")
		if err != nil {
			return nil, err
		}
		resource, err := form.required("resource")
		if err != nil {
			return nil, err
		}
		return h.s.exchangeRefresh(r.Context(), client, token, form.get("scope"), resource, urls.Resource)
	}
	return nil, fail("unsupported_grant_type", "Only authorization_code and refresh_token grants are supported")
}

func (h oauthHandlers) revoke(r *http.Request) (*httpapi.Response, error) {
	form, err := readForm(r, "client_id", "client_secret", "client_assertion_type", "client_assertion", "token")
	if err != nil {
		return nil, err
	}
	urls, err := h.s.URLs(r)
	if err != nil {
		return nil, err
	}
	cred, err := form.credentials(r)
	if err != nil {
		return nil, err
	}
	token, err := form.required("token")
	if err != nil {
		return nil, err
	}
	client, err := h.client(r, cred, urls.RevocationEndpoint)
	if err != nil {
		return nil, err
	}
	if err := h.s.revokeToken(r.Context(), client, token); err != nil {
		return nil, err
	}
	return httpapi.Empty(http.StatusOK), nil
}

// authorize 處理授權頁送出的「允許」或「取消」。
func (h oauthHandlers) authorize(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	form, err := readConsent(r)
	if err != nil {
		return nil, err
	}
	redirect, state := form.get("redirect_uri"), form.get("state")
	client, err := h.s.Client(r.Context(), form.get("client_id"))
	if err == nil && (client == nil || !client.AllowsRedirect(redirect)) {
		err = fail("invalid_client", "Unknown client_id or unregistered redirect_uri")
	}
	if err != nil { // 返回網址還不可信任，只能就地回應
		resp, failed := h.errorResponse(r, err)
		if failed != nil {
			return nil, failed
		}
		resp.Header.Set("Cache-Control", noStore)
		return resp, nil
	}
	result, err := h.decide(r, id, client, form)
	if err != nil {
		return nil, err
	}
	result.State = state
	return returnPage(redirect, result)
}

// decide 決定要送回 AI 工具的結果。使用者按下「允許」才會核發授權碼。
// error 只代表登入剛好失效，要就地請使用者重新登入，不送回 AI 工具。
func (h oauthHandlers) decide(r *http.Request, id auth.Identity, client *Client, form formBody) (Result, error) {
	failed := func(err error, issuer string) (Result, error) {
		h.report(r, err)
		return ErrorResult(err, "", issuer), nil
	}
	urls, err := h.s.URLs(r)
	if err != nil {
		return failed(err, "")
	}
	authorization, err := client.Authorize(AuthorizationRequest{
		ResponseType: form.get("response_type"), RedirectURI: form.get("redirect_uri"), Challenge: form.get("code_challenge"),
		ChallengeMode: form.get("code_challenge_method"), Scope: form.get("scope"), Resource: form.get("resource"),
	}, urls.Resource)
	if err != nil {
		return failed(err, urls.Issuer)
	}
	if form.get("decision") != "allow" {
		return Result{Error: "access_denied", Description: "The resource owner denied the authorization request", Issuer: urls.Issuer}, nil
	}
	code, err := h.s.issueCode(r.Context(), id, client, authorization)
	if _, gone := errors.AsType[*httpapi.RejectError](err); gone {
		return Result{}, err
	}
	if err != nil {
		return failed(err, urls.Issuer)
	}
	return Result{Code: code, Issuer: urls.Issuer}, nil
}

// returnHTML 用頁面內容導回 AI 工具，不能改成 3xx 轉址：全站的 CSP 有 form-action 'self'，
// 瀏覽器會擋下表單送出後轉到其他網域，使用者按了「允許」卻沒有任何反應。
const returnHTML = `<!doctype html>
<html lang="zh-TW">
<head>
<meta charset="utf-8" />
<meta http-equiv="refresh" content="0;url={{URL}}" />
<title>正在返回…</title>
</head>
<body>
<p>正在返回 MCP client，如果沒有自動跳轉，請點擊<a href="{{URL}}">這裡繼續</a>。</p>
</body>
</html>`

// returnPage 的網址已比對過註冊資料，而且只可能是 http 或 https，不會是 javascript: 這類網址。
// 不用 html/template，因為它會把 + 寫成 &#43;，和 Node 的輸出不同。
func returnPage(redirectURI string, result Result) (*httpapi.Response, error) {
	target, err := RedirectURL(redirectURI, result)
	if err != nil {
		return nil, err
	}
	page := strings.ReplaceAll(returnHTML, "{{URL}}", html.EscapeString(target))
	resp := httpapi.Bytes(http.StatusOK, "text/html; charset=utf-8", []byte(page))
	resp.Header.Set("Cache-Control", noStore)
	return resp, nil
}

// readConsent 對應 request.formData()，接受一般表單與 multipart。同名欄位取第一個。
func readConsent(r *http.Request) (formBody, error) {
	kind, params, _ := mime.ParseMediaType(httpapi.Header(r.Header, "Content-Type"))
	form := formBody{}
	switch kind {
	case "application/x-www-form-urlencoded":
		raw, err := readText(r)
		if err != nil {
			return nil, err
		}
		for _, p := range parseForm(strings.TrimPrefix(raw, "?")) {
			form[p.name] = append(form[p.name], p.value)
		}
		return form, nil
	case "multipart/form-data":
		parts := multipart.NewReader(r.Body, params["boundary"])
		for {
			part, err := parts.NextPart()
			if errors.Is(err, io.EOF) {
				return form, nil
			}
			if err != nil {
				return nil, err
			}
			b, err := io.ReadAll(part)
			if err != nil {
				return nil, err
			}
			text := strings.ToValidUTF8(string(b), "\uFFFD")
			if part.FileName() != "" { // 對應 String(File)
				text = "[object File]"
			}
			form[part.FormName()] = append(form[part.FormName()], text)
		}
	}
	return nil, errors.New("授權表單的格式不正確：" + textx.Slice(kind, 100))
}
