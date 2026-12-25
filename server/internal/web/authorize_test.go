package web_test

import (
	"maps"
	"net/url"
	"regexp"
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
		"<html><head><title>外框</title>", "讓 AI &#34;工具&#34; 看你的帳本？", "&lt;i&gt;王小明&lt;/i&gt;", `<dt>完成後回到</dt><dd class="break-all">client.example</dd>`,
		"<dt>可以看</dt>", "只能查詢（mcp:read）", "<dt>不能做</dt><dd>新增、修改或刪除紀錄。", "<dt>怎麼收回</dt>", `action="/api/oauth/authorize" method="post"`,
		`name="redirect_uri" value="https://client.example/callback"`,
	} {
		if !strings.Contains(body, want) {
			t.Errorf("授權頁沒有 %s", want)
		}
	}
	if strings.Contains(body, "<script>alert") || strings.Contains(body, "這台電腦上的程式") {
		t.Errorf("授權頁的內容不對：%s", body)
	}
	// 按 Enter 送出時用的是第一顆按鈕，一定要是「不允許」。
	buttons := regexp.MustCompile(`<button type="submit" value="(\w+)" class="[^"]*" name="decision">([^<]+)</button>`).FindAllStringSubmatch(body, -1)
	if len(buttons) != 2 || buttons[0][1] != "deny" || buttons[0][2] != "不允許" || buttons[1][1] != "allow" || buttons[1][2] != "允許連接" {
		t.Errorf("按鈕不對：%q", buttons)
	}

	// 會回到這台電腦的程式時要提醒。
	testdb.Exec(t, s.db, `INSERT INTO mcp_oauth_clients (client_id, client_name, redirect_uris, client_id_issued_at, created_at)
		VALUES ('local', '本機工具', '["http://127.0.0.1:7777/callback"]', 1, 1)`)
	local := maps.Clone(q)
	local["client_id"], local["redirect_uri"] = []string{"local"}, []string{"http://127.0.0.1:7777/callback"}
	if w = s.do("GET", "/oauth/authorize?"+local.Encode(), token); w.Code != 200 || !strings.Contains(w.Body.String(), "會回到這台電腦上的程式") || !strings.Contains(w.Body.String(), "127.0.0.1:7777") {
		t.Errorf("本機程式的授權頁得到 %d %s", w.Code, w.Body)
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
