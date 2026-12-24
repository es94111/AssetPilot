package web_test

import (
	"net/url"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func TestAuthorizePage(t *testing.T) {
	t.Parallel()
	s := newSite(t, export(t, nil, nil))
	testdb.Exec(t, s.db, "UPDATE users SET display_name = '<i>王小明</i>' WHERE id = 'u1'")
	testdb.Exec(t, s.db, `INSERT INTO mcp_oauth_clients (client_id, client_name, redirect_uris, client_id_issued_at, created_at)
		VALUES ('tool', 'AI "工具"', '["https://client.example/callback"]', 1, 1)`)
	token := s.signIn(t)
	q := url.Values{
		"client_id": {"tool"}, "response_type": {"code"}, "redirect_uri": {"https://client.example/callback"},
		"code_challenge": {strings.Repeat("a", 43)}, "code_challenge_method": {"S256"}, "scope": {"mcp:read"},
		"resource": {"https://asset.example/api/mcp"}, "state": {`"><script>alert(1)</script>`},
	}
	path := "/oauth/authorize?" + q.Encode()

	w := s.do("GET", path, "")
	if w.Code != 307 || !strings.HasPrefix(w.Header().Get("Location"), "/login?returnTo=%2Foauth%2Fauthorize%3Fclient_id%3Dtool%26") {
		t.Errorf("沒有登入得到 %d %s", w.Code, w.Header().Get("Location"))
	}

	w = s.do("GET", path, token)
	body := w.Body.String()
	if w.Code != 200 || w.Header().Get("Cache-Control") != private || !strings.Contains(w.Header().Get("Content-Security-Policy"), "form-action 'self'") {
		t.Errorf("得到 %d %v", w.Code, w.Header())
	}
	for _, want := range []string{
		"<html><head><title>外框</title>", "允許 MCP 讀取財務資料？", "AI &#34;工具&#34;", "&lt;i&gt;王小明&lt;/i&gt;", "完成後返回：client.example",
		`action="/api/oauth/authorize" method="post"`, `value="deny" class="login-btn-google" name="decision"`, `value="allow" class="login-btn-primary" name="decision"`,
		`name="redirect_uri" value="https://client.example/callback"`,
	} {
		if !strings.Contains(body, want) {
			t.Errorf("授權頁沒有 %s", want)
		}
	}
	if strings.Contains(body, "<script>alert") || strings.Contains(body, "本機 callback") {
		t.Errorf("授權頁的內容不對：%s", body)
	}

	q.Set("redirect_uri", "https://evil.example/")
	if w = s.do("GET", "/oauth/authorize?"+q.Encode(), token); w.Code != 200 || w.Header().Get("Location") != "" || !strings.Contains(w.Body.String(), "MCP client 的返回網址未註冊。") {
		t.Errorf("沒有註冊的返回網址得到 %d %s", w.Code, w.Header().Get("Location"))
	}
	q.Set("redirect_uri", "https://client.example/callback")
	q.Set("scope", "admin")
	if w = s.do("GET", "/oauth/authorize?"+q.Encode(), token); w.Code != 307 || !strings.HasPrefix(w.Header().Get("Location"), "https://client.example/callback?error=invalid_scope&") || w.Header().Get("Cache-Control") != private {
		t.Errorf("範圍錯誤得到 %d %v", w.Code, w.Header())
	}
}
