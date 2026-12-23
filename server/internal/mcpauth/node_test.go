package mcpauth

import (
	"encoding/base64"
	"encoding/json"
	"net/http"
	"net/url"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

type nodeCredential struct {
	ID, Token string
	Listed    credentialView
}

// Node 已經發出的憑證、連線、授權碼與密鑰，換成 Go 後不必重新設定。反過來也一樣，才能退回 Node。
func TestCredentialsWorkAcrossNodeAndGo(t *testing.T) {
	t.Parallel()
	db := testdb.New(t)
	s := newSite(t, db)
	s.clock.Store(time.Now().Truncate(time.Second).UnixMilli())
	newUsers(t, db, "u1")
	grant := func(client object) object {
		return object{"redirect_uris": []string{callback}, "token_endpoint_auth_method": client["method"], "client_name": "Node 工具"}
	}
	first := runNode(t, db,
		object{"do": "credential", "userId": "u1", "name": "我的工具", "allowCreate": true},
		object{"do": "credential", "userId": "u1", "name": "已撤銷", "revoke": true},
		object{"do": "credential", "userId": "u1", "name": "已到期", "expiresAt": 1000},
		object{"do": "register", "metadata": grant(object{"method": "none"})},
		object{"do": "register", "metadata": grant(object{"method": "client_secret_post"})},
	)
	valid, revoked, expired := read[nodeCredential](t, first[0]), read[nodeCredential](t, first[1]), read[nodeCredential](t, first[2])
	public, confidential := read[object](t, first[3]), read[object](t, first[4])
	want := &Credential{ID: valid.ID, UserID: "u1", Name: "我的工具", AllowCreate: true}
	if got, err := s.VerifyToken(t.Context(), valid.Token); err != nil || !reflect.DeepEqual(got, want) {
		t.Errorf("Node 發出的個人憑證得到 %+v %v", got, err)
	}
	for name, token := range map[string]string{"已撤銷": revoked.Token, "已到期": expired.Token} {
		if got, err := s.VerifyToken(t.Context(), token); got != nil || err != nil {
			t.Errorf("%s的憑證仍可使用：%+v %v", name, got, err)
		}
	}
	_, list, _ := s.send(t, newRequest("GET", "/api/user/mcp-credentials", "u1", nil))
	byName := map[string]credentialView{}
	raw, _ := json.Marshal(list["credentials"])
	for _, c := range read[[]credentialView](t, raw) {
		byName[c.Name] = c
	}
	for _, c := range []nodeCredential{revoked, expired} {
		if !reflect.DeepEqual(byName[c.Listed.Name], c.Listed) {
			t.Errorf("清單內容 %+v，Node 是 %+v", byName[c.Listed.Name], c.Listed)
		}
	}

	issue := func(client object) object {
		return object{"do": "code", "clientId": client["client_id"], "userId": "u1", "redirectUri": callback, "challenge": challenge}
	}
	codes := runNode(t, db, issue(public), issue(public), issue(confidential))
	exchange := func(form url.Values) object {
		return object{"do": "request", "method": "POST", "path": "/api/oauth/token", "body": form.Encode(),
			"headers": object{"Content-Type": "application/x-www-form-urlencoded"}}
	}
	granted := runNode(t, db, exchange(codeGrantForm(public["client_id"], read[string](t, codes[0]))),
		object{"do": "allow", "userId": "u1", "clientId": public["client_id"]})
	nodeTokens := read[object](t, json.RawMessage(read[struct{ Body string }](t, granted[0]).Body))
	if got := s.works(t, nodeTokens["access_token"]); got == nil || got.UserID != "u1" || got.Name != "Node 工具" || !got.AllowCreate || got.AllowUpdateNote {
		t.Errorf("Node 發出的 OAuth 權杖得到 %+v", got)
	}

	// Node 發出但還沒兌換的授權碼，以及 Node 發出的更新權杖與密鑰，都由 Go 接手。
	if code, body, w := s.send(t, newRequest("POST", "/api/oauth/token", "", codeGrantForm(public["client_id"], read[string](t, codes[1])))); code != 200 || body["scope"] != "mcp:read" {
		t.Errorf("Node 的授權碼由 Go 兌換得到 %d %s", code, w.Body)
	}
	form := codeGrantForm(confidential["client_id"], read[string](t, codes[2]))
	form.Del("client_id")
	r := newRequest("POST", "/api/oauth/token", "", form)
	r.SetBasicAuth(confidential["client_id"].(string), confidential["client_secret"].(string))
	if code, _, w := s.send(t, r); code != 200 {
		t.Errorf("Node 發出的密鑰得到 %d %s", code, w.Body)
	}
	code, goTokens, w := s.send(t, newRequest("POST", "/api/oauth/token", "", refreshForm(public["client_id"], nodeTokens["refresh_token"])))
	if code != 200 {
		t.Fatalf("Node 的更新權杖由 Go 換發得到 %d %s", code, w.Body)
	}

	// 退回 Node：Go 發出的都要能用。
	_, created, _ := s.send(t, newRequest("POST", "/api/user/mcp-credentials", "u1", object{"name": "Go 工具"}))
	goClient := s.newClient(t, object{"token_endpoint_auth_method": "client_secret_basic"})
	goForm := codeGrantForm(goClient["client_id"], s.newCode(t, "u1", goClient["client_id"]))
	goForm.Set("client_secret", goClient["client_secret"].(string))
	back := runNode(t, db,
		object{"do": "verify", "token": created["token"]},
		object{"do": "verify", "token": goTokens["access_token"]},
		exchange(goForm),
		exchange(refreshForm(public["client_id"], goTokens["refresh_token"])),
	)
	if got := read[object](t, back[0]); got["userId"] != "u1" || got["name"] != "Go 工具" {
		t.Errorf("Go 發出的個人憑證由 Node 驗證得到 %v", got)
	}
	if got := read[object](t, back[1]); got["userId"] != "u1" || got["allowCreate"] != true {
		t.Errorf("Go 發出的 OAuth 權杖由 Node 驗證得到 %v", got)
	}
	for i, what := range map[int]string{2: "授權碼", 3: "更新權杖"} {
		if got := read[struct {
			Status int
			Body   string
		}](t, back[i]); got.Status != 200 {
			t.Errorf("Go 發出的%s由 Node 處理得到 %+v", what, got)
		}
	}
}

// 同一批請求分別交給 Node 的路由函式與 Go，狀態碼、所有標頭和本文都要相同。
func TestResponsesMatchNode(t *testing.T) {
	t.Parallel()
	db := testdb.New(t)
	s := newSite(t, db)
	s.clock.Store(time.Now().Truncate(time.Second).UnixMilli())
	newUsers(t, db, "u1")
	public := s.newClient(t, nil)
	confidential := s.newClient(t, object{"token_endpoint_auth_method": "client_secret_basic", "grant_types": []string{"authorization_code"}})
	id, secretID := public["client_id"].(string), confidential["client_id"].(string)
	const form, jsonType = "application/x-www-form-urlencoded", "application/json"
	basic := func(id, secret string) string {
		return "Basic " + base64.StdEncoding.EncodeToString([]byte(id+":"+secret))
	}
	fakeCode, fakeRefresh := opaque(codePrefix), opaque(refreshTokenPrefix)
	good := codeGrantForm(id, fakeCode)
	with := func(base url.Values, change map[string]string) string {
		out := url.Values{}
		for k, v := range base {
			out[k] = v
		}
		for k, v := range change {
			if v == "" {
				out.Del(k)
			} else {
				out.Set(k, v)
			}
		}
		return out.Encode()
	}
	refresh := refreshForm(id, fakeRefresh)
	type call struct{ method, path, contentType, authorization, body string }
	var calls []call
	for _, path := range []string{"/.well-known/oauth-authorization-server", "/.well-known/oauth-protected-resource", "/.well-known/oauth-protected-resource/api/mcp"} {
		calls = append(calls, call{method: "GET", path: path}, call{method: "OPTIONS", path: path})
	}
	for _, path := range []string{"register", "token", "revoke"} {
		calls = append(calls, call{method: "OPTIONS", path: "/api/oauth/" + path})
	}
	for _, c := range [][2]string{
		{"", "{}"}, {"text/plain", "{}"}, {jsonType, ""}, {jsonType, "{"}, {jsonType, "null"}, {jsonType, "[]"}, {jsonType, "{}"}, {jsonType, `"x"`},
		{"Application/JSON; charset=utf-8", `{"redirect_uris":["http://client.example"]}`}, {jsonType, `{"redirect_uris":["https://a.example/#x"]}`},
		{jsonType, `{"redirect_uris":["https://a.example/"],"scope":"mcp:write"}`}, {jsonType, `{"redirect_uris":["https://a.example/"],"client_name":5}`},
		{jsonType, `{"x":"` + strings.Repeat("a", maxRegistration-8) + `"}`}, {jsonType, `{"x":"` + strings.Repeat("a", maxRegistration-7) + `"}`},
		{jsonType, `{"x":"` + strings.Repeat("中", maxRegistration/3) + `"}`}, {jsonType, "\ufeff{}"},
	} {
		calls = append(calls, call{"POST", "/api/oauth/register", c[0], "", c[1]})
	}
	for _, path := range []string{"/api/oauth/token", "/api/oauth/revoke"} {
		for _, body := range []string{
			"", "?client_id=" + id, "client_id=" + id, "client_id=" + id + "&client_id=" + id, "client_id=&client_id=", "client_secret=a&client_secret=b", "grant_type=a&grant_type=b",
			"token=a&token=b&client_id=" + id, "code=a&code=b", "code_verifier=a&code_verifier=b", "redirect_uri=a&redirect_uri=b", "refresh_token=a&refresh_token=b", "scope=a&scope=b",
			"resource=a&resource=b", "client_assertion=a&client_assertion=b", "client_assertion_type=a&client_assertion_type=b", "state=a&state=b&client_id=" + id, "client_id=missing&token=x&grant_type=x",
			"client_id=" + id + "&token=x", "client_id=" + id + "&token=" + opaque(AccessTokenPrefix), "client_id=" + id + "&client_secret=bad&token=x&grant_type=x",
			"client_id=" + id + "&client_assertion=a.b.c&token=x", "client_id=" + id + "&client_assertion=a.b.c&client_assertion_type=" + url.QueryEscape(assertionType) + "&token=x",
			"client_id=" + secretID + "&token=x", "client_id=%zz&token=x", "client_id=http%3A%2F%2Fclient.example%2Fc.json&token=x", "client_id=https%3A%2F%2F127.0.0.1%2Fc.json&token=x",
			"token=x", with(good, nil), with(good, map[string]string{"code": "bad"}), with(good, map[string]string{"code": ""}), with(good, map[string]string{"code_verifier": ""}),
			with(good, map[string]string{"redirect_uri": ""}), with(good, map[string]string{"resource": ""}), with(good, map[string]string{"resource": "x"}), with(good, map[string]string{"resource": resource + "#x"}),
			with(good, map[string]string{"grant_type": ""}), with(good, map[string]string{"grant_type": "password"}), with(refresh, nil), with(refresh, map[string]string{"refresh_token": ""}),
			with(refresh, map[string]string{"refresh_token": "x"}), with(refresh, map[string]string{"scope": "mcp:write"}), with(refresh, map[string]string{"resource": ""}), with(refresh, map[string]string{"resource": "https://other.example/api/mcp"}),
			with(refresh, map[string]string{"client_id": secretID, "client_secret": confidential["client_secret"].(string)}),
		} {
			calls = append(calls, call{"POST", path, form, "", body})
		}
		for _, header := range []string{
			basic(id, "bad"), basic(secretID, confidential["client_secret"].(string)), basic(secretID, opaque(secretPrefix)), basic("missing", "x"), basic("", "x"), basic(id, ""), "Bearer x", "Basic", "Basic !!!",
		} {
			calls = append(calls, call{"POST", path, form, header, "token=x&grant_type=x"}, call{"POST", path, form, header, "token=x&client_id=other"}, call{"POST", path, form, header, "token=x&client_secret=x"},
				call{"POST", path, form, header, "token=x&client_assertion=x"})
		}
		calls = append(calls, call{"POST", path, "", "", "client_id=" + id}, call{"POST", path, jsonType, "", "{}"}, call{"POST", path, "Application/X-WWW-Form-Urlencoded; charset=utf-8", "", "token=x"})
	}
	steps := make([]object, len(calls))
	for i, c := range calls {
		headers := object{}
		if c.contentType != "" {
			headers["Content-Type"] = c.contentType
		}
		if c.authorization != "" {
			headers["Authorization"] = c.authorization
		}
		steps[i] = object{"do": "request", "method": c.method, "path": c.path, "headers": headers}
		if c.method == "POST" {
			steps[i]["body"] = c.body
		}
	}
	seen := map[string]bool{}
	for i, raw := range runNode(t, db, steps...) {
		want := read[struct {
			Status  int
			Headers map[string]string
			Body    string
		}](t, raw)
		c := calls[i]
		r := newRequest(c.method, c.path, "", nil)
		if c.method == "POST" {
			r = newRequest(c.method, c.path, "", c.body)
		}
		r.Header = http.Header{}
		for name, v := range steps[i]["headers"].(object) {
			r.Header.Set(name, v.(string))
		}
		status, _, w := s.send(t, r)
		headers := map[string]string{}
		for name, values := range w.Header() {
			headers[strings.ToLower(name)] = strings.Join(values, ", ")
		}
		if want.Headers["content-type"] == "text/plain;charset=UTF-8" && c.contentType == "" && want.Status == 204 {
			delete(want.Headers, "content-type")
		}
		if status != want.Status || !reflect.DeepEqual(headers, want.Headers) || !sameJSON(w.Body.String(), want.Body) {
			t.Errorf("%s %s %q %q %.150q\n得到 %d %v %s\n應為 %d %v %s", c.method, c.path, c.contentType, c.authorization, c.body, status, headers, w.Body, want.Status, want.Headers, want.Body)
		}
		seen[want.Body] = true
	}
	if len(seen) < 30 {
		t.Errorf("只涵蓋 %d 種回應", len(seen))
	}
}

func sameJSON(a, b string) bool {
	var x, y any
	if json.Unmarshal([]byte(a), &x) != nil || json.Unmarshal([]byte(b), &y) != nil {
		return a == b
	}
	return reflect.DeepEqual(x, y)
}
