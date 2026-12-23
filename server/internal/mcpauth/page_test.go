package mcpauth

import (
	"errors"
	"net/url"
	"reflect"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func consentQuery(clientID any, change map[string]string) string {
	q := url.Values{
		"client_id": {clientID.(string)}, "response_type": {"code"}, "redirect_uri": {callback}, "code_challenge": {challenge},
		"code_challenge_method": {"S256"}, "scope": {"mcp:read"}, "resource": {resource}, "state": {"s 1&2"},
	}
	for name, value := range change {
		q.Set(name, value)
	}
	return q.Encode()
}

// page 取得授權頁的內容，或是它要轉去的位置。
func (s *site) page(t *testing.T, query string) (page *AuthorizePage, location, returnTo string) {
	t.Helper()
	page, err := s.AuthorizePage(newRequest("GET", "/oauth/authorize?"+query, "", nil), func(to string) (auth.PageUser, error) {
		returnTo = to
		return auth.PageUser{ID: "u1", DisplayName: "王小明"}, nil
	})
	if reject, ok := errors.AsType[*httpapi.RejectError](err); ok {
		return nil, reject.Response.Header.Get("Location"), returnTo
	}
	if err != nil {
		t.Fatal(err)
	}
	return page, "", returnTo
}

func TestAuthorizePage(t *testing.T) {
	t.Parallel()
	s := newSite(t, testdb.New(t))
	client := s.newClient(t, object{"client_name": "工具 <b>"})
	id := client["client_id"]
	got, _, returnTo := s.page(t, consentQuery(id, nil))
	want := &AuthorizePage{
		ClientName: "工具 <b>", UserName: "王小明", Scope: "mcp:read", RedirectHost: "client.example",
		Fields: []Field{
			{"client_id", id.(string)}, {"response_type", "code"}, {"redirect_uri", callback}, {"code_challenge", challenge},
			{"code_challenge_method", "S256"}, {"scope", "mcp:read"}, {"resource", resource}, {"state", "s 1&2"},
		},
	}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("得到 %+v", got)
	}
	if returnTo != "/oauth/authorize?"+consentQuery(id, nil) {
		t.Errorf("登入後要回到同一次授權，得到 %s", returnTo)
	}

	local := s.newClient(t, object{"redirect_uris": []string{"http://127.0.0.1/callback"}})
	got, _, _ = s.page(t, consentQuery(local["client_id"], map[string]string{"redirect_uri": "http://127.0.0.1:4321/callback"}))
	if got == nil || !got.Loopback || got.RedirectHost != "127.0.0.1:4321" {
		t.Errorf("本機的 AI 工具得到 %+v", got)
	}
}

// AUTH-03：返回網址不可信任時就地顯示錯誤，其他錯誤才帶著 error 轉回去。
func TestAuthorizePageErrors(t *testing.T) {
	t.Parallel()
	s := newSite(t, testdb.New(t))
	id := s.newClient(t, nil)["client_id"]
	for _, c := range []struct {
		name, query, message string
	}{
		{"沒有 client_id", "state=1&empty=", "授權請求缺少 client_id。"},
		{"不認得的工具", consentQuery("nobody", nil), "找不到這個 MCP client，請回到 AI 工具重新連線。"},
		{"外站的返回網址", consentQuery(id, map[string]string{"redirect_uri": "https://evil.example/"}), "MCP client 的返回網址未註冊。"},
		{"相似的返回網址", consentQuery(id, map[string]string{"redirect_uri": callback + "/x"}), "MCP client 的返回網址未註冊。"},
		{"沒有返回網址", consentQuery(id, map[string]string{"redirect_uri": ""}), "MCP client 的返回網址未註冊。"},
		{"其他參數也錯", consentQuery(id, map[string]string{"redirect_uri": "//evil.example", "response_type": "token"}), "MCP client 的返回網址未註冊。"},
		{"重複的返回網址以第一個為準", "redirect_uri=https%3A%2F%2Fevil.example&" + consentQuery(id, nil), "MCP client 的返回網址未註冊。"},
	} {
		got, location, _ := s.page(t, c.query)
		if location != "" || got == nil || got.Message != c.message || !strings.HasPrefix(got.LoginURL, "/login?returnTo=%2Foauth%2Fauthorize%3F") {
			t.Errorf("%s得到 %+v，轉到 %q", c.name, got, location)
		}
	}
	if got, _, _ := s.page(t, "state=a%20b&empty="); got.LoginURL != "/login?returnTo=%2Foauth%2Fauthorize%3Fstate%3Da%2Bb" {
		t.Errorf("重新登入的連結是 %s", got.LoginURL)
	}

	for name, change := range map[string]map[string]string{
		"unsupported_response_type": {"response_type": "token"},
		"invalid_scope":             {"scope": "admin"},
		"invalid_request":           {"code_challenge": "short"},
		"invalid_target":            {"resource": "https://other.example/api/mcp"},
	} {
		got, location, _ := s.page(t, consentQuery(id, change))
		u, err := url.Parse(location)
		code := u.Query().Get("error")
		if name == "invalid_target" {
			name = "invalid_request" // 沿用 Node 的代碼
		}
		if err != nil || got != nil || !strings.HasPrefix(location, callback+"?") || code != name || u.Query().Get("error_description") == "" || u.Query().Get("state") != "s 1&2" {
			t.Errorf("%s得到 %+v，轉到 %q", name, got, location)
		}
	}
}

// 沒有登入時不能透露這個 AI 工具存不存在。
func TestAuthorizePageNeedsLogin(t *testing.T) {
	t.Parallel()
	s := newSite(t, testdb.New(t))
	denied := errors.New("要登入")
	for _, id := range []any{"nobody", s.newClient(t, nil)["client_id"]} {
		page, err := s.AuthorizePage(newRequest("GET", "/oauth/authorize?"+consentQuery(id, nil), "", nil), func(string) (auth.PageUser, error) {
			return auth.PageUser{}, denied
		})
		if page != nil || !errors.Is(err, denied) {
			t.Errorf("得到 %+v %v", page, err)
		}
	}
}
