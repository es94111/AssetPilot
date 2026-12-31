package web_test

import (
	"compress/gzip"
	"context"
	"io"
	"io/fs"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/app"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/noderef"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
	"github.com/es94111/AssetPilot/server/internal/web"
)

const (
	repo    = "../../.."
	private = "private, no-cache, no-store, max-age=0, must-revalidate"
	shared  = "s-maxage=31536000"
)

var large = strings.Repeat("資料 data ", 500)

// export 產生一份假的匯出資料夾，每一頁都有 Next.js 會輸出的三種檔案。
func export(t testing.TB, pages []string, files map[string]string) string {
	t.Helper()
	dir := t.TempDir()
	all := map[string]string{
		"index.html": "首頁", "index.txt": "首頁資料", "__next._tree.txt": "首頁樹",
		"404.html": "找不到頁面", "_not-found.html": "找不到頁面", "_not-found.txt": "x",
		"shell.html":                 `<html><head><title>外框</title></head><body><!--content--></body></html>`,
		"_next/static/chunks/abc.js": large,
		"favicon.ico":                "圖示",
	}
	for _, p := range append(pages, "/login") {
		name := strings.TrimPrefix(p, "/")
		if name == "" {
			continue
		}
		all[name+".html"], all[name+".txt"], all[name+"/__next._tree.txt"] = p+large, p+" 資料", p+" 樹"
	}
	for name, body := range files {
		all[name] = body
	}
	for name, body := range all {
		at := filepath.Join(dir, filepath.FromSlash(name))
		if err := os.MkdirAll(filepath.Dir(at), 0o750); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(at, []byte(body), 0o600); err != nil {
			t.Fatal(err)
		}
	}
	return dir
}

type site struct {
	http.Handler
	app *app.App
	db  *store.Store
}

// newSite 組出完整的伺服器：入口檢查、路由、登入與網頁。
func newSite(t testing.TB, dir string) *site {
	t.Helper()
	files, err := web.Open(dir)
	if err != nil {
		t.Fatal(err)
	}
	db := testdb.New(t)
	testdb.User(t, db, "u1")
	a, err := app.New(t.Context(), app.Options{
		Env: config.FromMap(map[string]string{
			"DATABASE_URL": db.Pool.Config().ConnString(), "JWT_SECRET": "test-jwt-secret-not-for-production",
			"NODE_ENV": "production", "GO_ROUTES": "all", "APP_URL": "https://asset.example",
		}),
		Log: slog.New(slog.DiscardHandler), Now: time.Now, HTTP: &http.Client{Timeout: time.Second}, Web: files,
	})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = a.Close(context.Background()) })
	return &site{a.Handler, a, db}
}

func (s *site) signIn(t testing.TB) string {
	t.Helper()
	if err := s.app.Check(t.Context()); err != nil {
		t.Fatal(err)
	}
	session, err := s.app.Deps.Auth.CreateSession(t.Context(), httptest.NewRequest("POST", "/", nil), "u1", 0)
	if err != nil {
		t.Fatal(err)
	}
	return session.Token
}

func (s *site) do(method, path, token string, headers ...string) *httptest.ResponseRecorder {
	r := httptest.NewRequest(method, path, nil)
	if token != "" {
		r.Header.Set("Cookie", auth.CookieName+"="+token)
	}
	for i := 0; i < len(headers); i += 2 {
		r.Header.Set(headers[i], headers[i+1])
	}
	w := httptest.NewRecorder()
	s.ServeHTTP(w, r)
	return w
}

func threeFiles(page string) []string {
	if page == "/" {
		return []string{"/", "/index.txt", "/__next._tree.txt"}
	}
	return []string{page, page + ".txt", page + "/__next._tree.txt"}
}

// nodePages 讀出參考版本裡的每一頁。
func nodePages(t *testing.T) (protected, public []string, moved map[string]string) {
	t.Helper()
	moved = map[string]string{}
	target := regexp.MustCompile(`redirect\(['"]([^'"]+)['"]\)`)
	root := filepath.Join(noderef.Dir(t), "app")
	err := filepath.WalkDir(root, func(name string, _ fs.DirEntry, err error) error {
		if err != nil || filepath.Base(name) != "page.tsx" {
			return err
		}
		b, err := os.ReadFile(name)
		if err != nil {
			return err
		}
		rel, _ := filepath.Rel(root, filepath.Dir(name))
		page, source := "/"+strings.TrimPrefix(filepath.ToSlash(rel), "."), string(b)
		to := target.FindStringSubmatch(source)
		switch {
		case page == "/oauth/authorize", strings.Contains(source, "notFound()"): // 由 Go 產生；已停用的 LINE 回呼
		case strings.Contains(source, "await requireServerAuth("), strings.Contains(source, "await requireLedgerSettingsAuth("):
			protected = append(protected, page)
		case page != "/" && to != nil:
			moved[page] = to[1]
		default:
			public = append(public, page)
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	if len(protected) != 28 || len(public) != 11 || len(moved) != 8 {
		t.Fatalf("讀到 %d 個要登入、%d 個公開、%d 個轉址的頁面，請確認這個測試還看得懂原始碼", len(protected), len(public), len(moved))
	}
	return protected, public, moved
}

// WEB-01、SEC-08：哪些頁面要登入與 Next.js 逐頁相同，三種檔案都要檢查。沒有列出的新頁面預設要登入。
func TestPagesMatchNode(t *testing.T) {
	t.Parallel()
	protected, public, moved := nodePages(t)
	public = append(public, "/account-deletion") // Go 版新增的公開刪帳說明。
	s := newSite(t, export(t, append(append([]string{"/brand-new", "/brand/new", "/settings"}, protected...), public...), map[string]string{"notes.json": "{}"}))
	token := s.signIn(t)
	for _, page := range append(protected, "/brand-new", "/brand/new") {
		for _, path := range threeFiles(page) {
			want := "/login"
			switch page {
			case "/settings/ledgers":
				want += "?returnTo=%2Fsettings%2Fledgers"
			case "/settings/admin":
				want += "?returnTo=%2Fsettings%2Fadmin"
			case "/settings/account": // 這兩頁 Node 不會記，見 PARITY.md
				want += "?returnTo=%2Fsettings%2Faccount"
			case "/settings/export":
				want += "?returnTo=%2Fsettings%2Fexport"
			}
			for name, cookie := range map[string]string{"沒有登入": "", "無效的登入": "bad"} {
				if w := s.do("GET", path, cookie); w.Code != 307 || w.Header().Get("Location") != want || strings.Contains(w.Body.String(), "資料") {
					t.Errorf("%s %s 得到 %d %q", name, path, w.Code, w.Header().Get("Location"))
				}
			}
			if w := s.do("GET", path, token); w.Code != 200 || !strings.HasPrefix(w.Body.String(), page) || w.Header().Get("Cache-Control") != private {
				t.Errorf("已登入 %s 得到 %d %v", path, w.Code, w.Header())
			}
		}
		if w := s.do("GET", page+".html", token); w.Code != 404 {
			t.Errorf("%s.html 得到 %d，和現在一樣要是 404", page, w.Code)
		}
	}
	for _, page := range public {
		for _, path := range threeFiles(page) {
			if w := s.do("GET", path, ""); w.Code != 200 {
				t.Errorf("公開頁 %s 得到 %d %s", path, w.Code, w.Header().Get("Location"))
			}
		}
	}
	if w := s.do("GET", "/notes.json", ""); w.Code != 307 {
		t.Errorf("沒有列為公開的檔案得到 %d", w.Code)
	}
	if w := s.do("GET", "/notes.json", token); w.Code != 200 || w.Header().Get("Cache-Control") != private {
		t.Errorf("登入後讀取沒有列為公開的檔案得到 %d %v", w.Code, w.Header())
	}
	// v7 的 /settings 是設定的首頁，不再轉到帳號頁。
	if w := s.do("GET", "/settings", ""); w.Code != 307 || w.Header().Get("Location") != "/login" {
		t.Errorf("沒有登入時 /settings 得到 %d %s", w.Code, w.Header().Get("Location"))
	}
	if w := s.do("GET", "/settings", token); w.Code != 200 || w.Header().Get("Cache-Control") != private {
		t.Errorf("/settings 得到 %d %v", w.Code, w.Header())
	}
	delete(moved, "/settings")
	for from, to := range moved {
		if w := s.do("GET", from+"?a=1", ""); w.Code != 307 || w.Header().Get("Location") != "/login" {
			t.Errorf("沒有登入時 %s 得到 %d %s", from, w.Code, w.Header().Get("Location"))
		}
		if w := s.do("GET", from+"?a=1", token); w.Code != 307 || w.Header().Get("Location") != to || w.Header().Get("Cache-Control") != shared {
			t.Errorf("%s 得到 %d %v", from, w.Code, w.Header())
		}
	}
}

// Next.js 把 app/(shell)/ 裡的頁面放進同名的資料夾，檔名還有 !，瀏覽器都不會編碼。
func TestGroupedPages(t *testing.T) {
	t.Parallel()
	const code, segment = "/_next/static/chunks/app/(shell)/page-1.js", "/dashboard/__next.!KHNoZWxsKQ.dashboard.__PAGE__.txt"
	s := newSite(t, export(t, []string{"/dashboard"}, map[string]string{code[1:]: "程式", segment[1:]: "片段"}))
	token := s.signIn(t)
	encode := strings.NewReplacer("(", "%28", ")", "%29", "!", "%21").Replace
	for _, path := range []string{code, encode(code)} { // 有些代理會先編碼
		if w := s.do("GET", path, ""); w.Code != 200 || w.Body.String() != "程式" {
			t.Errorf("%s 得到 %d %s", path, w.Code, w.Body)
		}
	}
	for _, path := range []string{segment, encode(segment)} {
		if w := s.do("GET", path, token); w.Code != 200 || w.Body.String() != "片段" {
			t.Errorf("%s 得到 %d %s", path, w.Code, w.Body)
		}
		if w := s.do("GET", path, ""); w.Code != 307 || w.Header().Get("Location") != "/login" {
			t.Errorf("沒有登入時 %s 得到 %d %s", path, w.Code, w.Header().Get("Location"))
		}
	}
}

// public/ 裡的檔案都不必登入，新增檔案時不能忘記列出來。
func TestPublicFilesNeedNoLogin(t *testing.T) {
	t.Parallel()
	files := map[string]string{}
	root := filepath.Join(repo, "public")
	err := filepath.WalkDir(root, func(name string, entry fs.DirEntry, err error) error {
		if err == nil && !entry.IsDir() {
			rel, _ := filepath.Rel(root, name)
			files[filepath.ToSlash(rel)] = "內容"
		}
		return err
	})
	if err != nil || len(files) < 10 {
		t.Fatalf("讀到 %d 個檔案 %v", len(files), err)
	}
	s := newSite(t, export(t, nil, files))
	for name := range files {
		if w := s.do("GET", "/"+name, ""); w.Code != 200 || w.Body.String() != "內容" {
			t.Errorf("%s 得到 %d", name, w.Code)
		}
	}
}

func TestHomeAndInvites(t *testing.T) {
	t.Parallel()
	s := newSite(t, export(t, []string{"/settings/ledgers", "/settings/admin", "/settings/account", "/settings/export", "/dashboard"}, nil))
	for _, path := range threeFiles("/") {
		if w := s.do("GET", path, ""); w.Code != 200 || w.Header().Get("Cache-Control") != private {
			t.Errorf("%s 得到 %d %v", path, w.Code, w.Header())
		}
		if w := s.do("GET", path, "anything"); w.Code != 307 || w.Header().Get("Location") != "/dashboard" || w.Header().Get("Cache-Control") != private {
			t.Errorf("有登入 Cookie 時 %s 得到 %d %v", path, w.Code, w.Header())
		}
	}
	token := s.signIn(t)
	hex := strings.Repeat("Ab", 32)
	back := "/login?returnTo=%2Fsettings%2Fledgers"
	for _, c := range []struct{ path, cookie, want string }{
		{"/settings/ledgers?invite=" + hex, "", back + "%3Finvite%3D" + hex},
		{"/settings/ledgers.txt?invite=" + hex + "&_rsc=x1", "", back + "%3Finvite%3D" + hex},
		{"/settings/ledgers/__next._tree.txt?_rsc=x1", "", back},
		{"/settings/ledgers?invite=" + hex, "bad", back + "%3Finvite%3D" + strings.ToLower(hex)},
		{"/settings/ledgers.txt?invite=" + hex, "bad", back + "%3Finvite%3D" + strings.ToLower(hex)},
		{"/settings/ledgers?invite=https://evil.example", "bad", back},
		{"/settings/ledgers?invite=" + hex + "0", "bad", back},
		{"/settings/ledgers?returnTo=https://evil.example", "bad", back},
		{"/settings/ledgers?invited=1", "", back + "%3Finvited%3D1"},
		{"/settings/ledgers?invited=1&openExternalBrowser=1", "", back + "%3Finvited%3D1%26openExternalBrowser%3D1"},
		{"/settings/ledgers?invited=1&openExternalBrowser=1", "bad", back + "%3Finvited%3D1"},
		{"/settings/ledgers.txt?invited=1&_rsc=x1", "bad", back + "%3Finvited%3D1"},
		{"/settings/ledgers?invited=1&invite=" + hex, "bad", back + "%3Finvite%3D" + strings.ToLower(hex)},
		{"/settings/ledgers?invited=//evil.example", "bad", back},
		{"/settings/admin?tab=users&_rsc=x&returnTo=//evil", "bad", "/login?returnTo=%2Fsettings%2Fadmin%3Ftab%3Dusers"},
		{"/settings/admin?tab=unknown", "", "/login?returnTo=%2Fsettings%2Fadmin"},
		{"/settings/account?open=security&_rsc=x&returnTo=//evil", "bad", "/login?returnTo=%2Fsettings%2Faccount%3Fopen%3Dsecurity"},
		{"/settings/account?appleLinked=1", "", "/login?returnTo=%2Fsettings%2Faccount%3FappleLinked%3D1"},
		{"/settings/export?tab=//evil", "bad", "/login?returnTo=%2Fsettings%2Fexport"},
		{"/dashboard?returnTo=//evil.example", "bad", "/login"},
		{"/dashboard?returnTo=//evil.example", "", "/login"},
	} {
		if w := s.do("GET", c.path, c.cookie); w.Code != 307 || w.Header().Get("Location") != c.want {
			t.Errorf("%s（%q）轉到 %q，應為 %q", c.path, c.cookie, w.Header().Get("Location"), c.want)
		}
	}
	if w := s.do("GET", "/settings/ledgers?invite="+hex, token); w.Code != 200 {
		t.Errorf("已登入開啟邀請連結得到 %d", w.Code)
	}
}

// 邀請的權杖在這兩頁的網址裡，不能跟著 Referer 送出去。其他頁面照入口的設定。
func TestInviteReferrer(t *testing.T) {
	s := newSite(t, export(t, []string{"/settings/ledgers", "/settings/account"}, nil))
	token := s.signIn(t)
	for path, want := range map[string]string{
		"/login": "strict-origin", "/login?returnTo=%2Fsettings%2Fledgers%3Finvite%3Dabc": "strict-origin", "/settings/ledgers?invite=abc": "strict-origin",
		"/settings/account": "strict-origin-when-cross-origin",
	} {
		w := s.do("GET", path, token)
		if got := w.Header().Values("Referrer-Policy"); w.Code != 200 || len(got) != 1 || got[0] != want {
			t.Errorf("%s 得到 %d %q，應為 %q", path, w.Code, got, want)
		}
	}
}

func TestOddAddresses(t *testing.T) {
	t.Parallel()
	s := newSite(t, export(t, []string{"/finance/goals"}, nil))
	token := s.signIn(t)
	for _, c := range []struct {
		path     string
		code     int
		location string
	}{
		{"/finance/goals/", 308, "/finance/goals"},
		{"//finance//goals", 308, "/finance/goals"},
		{"/x/../finance/goals", 200, ""},
		{"/x/%2e%2e/finance/goals", 200, ""},
		{"/finance/%67oals", 404, ""},
		{"/Finance/Goals", 404, ""},
		{"/finance/goals.HTML", 404, ""},
		{"/finance", 404, ""},
		{"/finance/goals/x", 404, ""},
		{"/..%2f..%2fetc%2fpasswd", 404, ""},
		{"/../../etc/passwd", 404, ""},
		{"/shell.html", 404, ""},
		{"/shell", 404, ""},
		{"/404", 404, ""},
		{"/404.html", 404, ""},
		{"/_not-found", 404, ""},
		{"/_not-found.txt", 404, ""},
		{"/index", 404, ""},
		{"/index.html", 404, ""},
		{"/finance/goals%00", 404, ""},
	} {
		w := s.do("GET", c.path, token)
		if w.Code != c.code || w.Header().Get("Location") != c.location {
			t.Errorf("%s 得到 %d %q，應為 %d %q", c.path, w.Code, w.Header().Get("Location"), c.code, c.location)
		}
		if w.Code == 404 && (w.Body.String() != "找不到頁面" || w.Header().Get("Cache-Control") != private || w.Header().Get("Content-Type") != "text/html; charset=utf-8" || w.Header().Get("Content-Security-Policy") == "") {
			t.Errorf("%s 的 404 頁不對：%v", c.path, w.Header())
		}
	}
	if w := s.do("GET", "/_next/static/nope.js", ""); w.Code != 404 || w.Body.String() != "Not Found" || w.Header().Get("Cache-Control") != private {
		t.Errorf("不存在的資源得到 %d %v，不能讓瀏覽器永久記住", w.Code, w.Header())
	}
}

func TestMethods(t *testing.T) {
	t.Parallel()
	s := newSite(t, export(t, []string{"/finance/goals"}, nil))
	token := s.signIn(t)
	for _, path := range []string{"/login", "/finance/goals", "/favicon.ico", "/accounts", "/oauth/authorize"} {
		for _, method := range []string{"POST", "PUT", "DELETE", "OPTIONS"} {
			if w := s.do(method, path, token); w.Code != 405 || w.Header().Get("Allow") != "GET, HEAD" {
				t.Errorf("%s %s 得到 %d %v", method, path, w.Code, w.Header())
			}
		}
	}
	if w := s.do("POST", "/nope", token); w.Code != 404 {
		t.Errorf("POST /nope 得到 %d", w.Code)
	}
	for _, path := range []string{"/login", "/finance/goals", "/_next/static/chunks/abc.js", "/favicon.ico"} {
		for _, encoding := range []string{"", "gzip"} {
			get, head := s.do("GET", path, token, "Accept-Encoding", encoding), s.do("HEAD", path, token, "Accept-Encoding", encoding)
			if head.Code != 200 || head.Body.Len() != 0 || head.Header().Get("Content-Length") != get.Header().Get("Content-Length") || get.Header().Get("Content-Length") == "" {
				t.Errorf("HEAD %s 得到 %d %v", path, head.Code, head.Header())
			}
		}
	}
}

func TestCachingAndCompression(t *testing.T) {
	t.Parallel()
	s := newSite(t, export(t, []string{"/dashboard", "/privacy"}, map[string]string{"sw.js": large, "icons/a.png": large, "fonts/OFL.txt": large}))
	token := s.signIn(t)
	for path, want := range map[string][2]string{
		"/login":                      {shared, "text/html; charset=utf-8"},
		"/login.txt":                  {shared, "text/x-component"},
		"/privacy":                    {private, "text/html; charset=utf-8"},
		"/dashboard":                  {private, "text/html; charset=utf-8"},
		"/dashboard.txt":              {private, "text/x-component"},
		"/favicon.ico":                {"public, max-age=0, must-revalidate", "image/x-icon"},
		"/fonts/OFL.txt":              {"public, max-age=0", "text/plain; charset=UTF-8"},
		"/icons/a.png":                {"public, max-age=86400, stale-while-revalidate=604800", "image/png"},
		"/sw.js":                      {"no-cache, no-store, must-revalidate", "application/javascript; charset=UTF-8"},
		"/_next/static/chunks/abc.js": {"public, max-age=31536000, immutable", "application/javascript; charset=UTF-8"},
	} {
		plain, zipped := s.do("GET", path, tokenFor(path, token)), s.do("GET", path, tokenFor(path, token), "Accept-Encoding", "br, gzip")
		if got := [2]string{plain.Header().Get("Cache-Control"), plain.Header().Get("Content-Type")}; got != want {
			t.Errorf("%s 的標頭是 %q，應為 %q", path, got, want)
		}
		if plain.Header().Get("X-Content-Type-Options") != "nosniff" {
			t.Errorf("%s 沒有安全標頭", path)
		}
		text := plain.Body.Len() > 1024 && !strings.HasPrefix(want[1], "image/")
		if got := zipped.Header().Get("Content-Encoding") == "gzip"; got != text {
			t.Errorf("%s 壓縮：%v，應為 %v", path, got, text)
		}
		if text {
			if zr, err := gzip.NewReader(zipped.Body); err != nil {
				t.Error(err)
			} else if body, err := io.ReadAll(zr); err != nil || string(body) != plain.Body.String() || plain.Header().Get("Vary") != "Accept-Encoding" {
				t.Errorf("%s 解壓縮後內容不同 %v", path, err)
			}
		}
		tag := plain.Header().Get("Etag")
		if want[0] == private {
			if tag != "" || plain.Header().Get("Last-Modified") != "" {
				t.Errorf("%s 不能儲存，不該有 ETag", path)
			}
			continue
		}
		if tag == "" || zipped.Header().Get("Etag") != tag {
			t.Errorf("%s 的 ETag 是 %q 與 %q", path, tag, zipped.Header().Get("Etag"))
		}
		for _, encoding := range []string{"", "gzip"} {
			w := s.do("GET", path, tokenFor(path, token), "If-None-Match", `"other", `+tag, "Accept-Encoding", encoding)
			if w.Code != 304 || w.Body.Len() != 0 || w.Header().Get("Etag") != tag || w.Header().Get("Cache-Control") != want[0] || w.Header().Get("Content-Encoding") != "" {
				t.Errorf("%s 沒有改變時得到 %d %v", path, w.Code, w.Header())
			}
		}
		if w := s.do("GET", path, tokenFor(path, token), "If-None-Match", `"other"`); w.Code != 200 {
			t.Errorf("%s 改變後得到 %d", path, w.Code)
		}
	}
	w := s.do("GET", "/_next/static/chunks/abc.js", "", "Range", "bytes=0-9", "Accept-Encoding", "gzip")
	if w.Code != 206 || w.Body.String() != large[:10] || w.Header().Get("Content-Encoding") != "" || !strings.HasPrefix(w.Header().Get("Content-Range"), "bytes 0-9/") {
		t.Errorf("Range 得到 %d %v", w.Code, w.Header())
	}
	if w := s.do("GET", "/login", "", "Range", "bytes=0-9"); w.Code != 200 {
		t.Errorf("頁面和現在一樣不支援 Range，得到 %d", w.Code)
	}
}

// tokenFor 讓公開的內容用未登入的狀態測試。
func tokenFor(path, token string) string {
	if strings.HasPrefix(path, "/dashboard") {
		return token
	}
	return ""
}

// 資料庫還沒準備好時，要登入的頁面顯示錯誤頁，不能當成沒登入而轉到登入頁。
func TestDatabaseUnavailable(t *testing.T) {
	t.Parallel()
	s := newSite(t, export(t, []string{"/dashboard"}, nil))
	for _, path := range threeFiles("/dashboard") {
		w := s.do("GET", path, "token")
		if w.Code != 503 || !strings.Contains(w.Body.String(), "服務暫時無法使用") || !strings.HasPrefix(w.Body.String(), "<html><head><title>外框") || w.Header().Get("Cache-Control") != private {
			t.Errorf("%s 得到 %d %v %s", path, w.Code, w.Header(), w.Body)
		}
	}
	if w := s.do("GET", "/login", ""); w.Code != 200 {
		t.Errorf("登入頁得到 %d", w.Code)
	}
}

func TestOpenRejectsIncompleteFolder(t *testing.T) {
	t.Parallel()
	if _, err := web.Open(filepath.Join(t.TempDir(), "none")); err == nil || !strings.Contains(err.Error(), "build:web") {
		t.Errorf("找不到資料夾時得到 %v", err)
	}
	for _, name := range []string{"index.html", "login.html", "404.html", "shell.html"} {
		dir := export(t, nil, nil)
		if err := os.Remove(filepath.Join(dir, name)); err != nil {
			t.Fatal(err)
		}
		if _, err := web.Open(dir); err == nil {
			t.Errorf("少了 %s 仍可啟動", name)
		}
	}
	if _, err := web.Open(export(t, nil, map[string]string{"shell.html": "<html></html>"})); err == nil {
		t.Error("外框沒有放內容的位置仍可啟動")
	}
}
