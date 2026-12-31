package web

import (
	"bytes"
	"io"
	"io/fs"
	"log/slog"
	"net/http"
	"regexp"
	"slices"
	"strconv"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/mcpauth"
)

// 頁面的快取設定，與 Next.js 實際送出的相同。
const (
	private = "private, no-cache, no-store, max-age=0, must-revalidate"
	shared  = "s-maxage=31536000"
)

const ledgersPage, authorizePath = "/settings/ledgers", "/oauth/authorize"

// publicPages 是不必登入的頁面，沒列出來的一律要登入。TestPagesMatchNode 會和 app/ 逐頁核對。
var publicPages = map[string]string{
	"/": private, "/privacy": private, "/terms": private, "/api-credits": private, "/account-deletion": private,
	"/login": shared, "/login/recovery": shared, "/setup": shared, "/mcp": shared, "/offline": shared,
	"/app/google-callback": shared, "/app/passkey-login": shared,
}

// 不必登入的檔案，都是建置產物或 public/ 裡的東西，不含使用者資料。
var (
	publicFiles    = []string{"/favicon.ico", "/favicon.svg", "/logo.svg", "/sw.js", "/manifest.webmanifest"}
	publicPrefixes = []string{"/_next/static/", "/icons/", "/fonts/", "/.well-known/"}
)

// redirects 是改版前的網址。和現在一樣不保留查詢參數。
var redirects = map[string]string{
	"/accounts": "/finance/accounts", "/admin": "/settings/admin", "/budgets": "/finance/budget",
	"/categories": "/finance/categories", "/reports": "/finance/reports",
	"/stocks": "/stocks/portfolio", "/transactions": "/finance/transactions",
}

// Site 處理所有不屬於 API 的網址。外層要有 httpapi.Entry，安全標頭與網址整理都在那裡。
type Site struct {
	files *Files
	d     *core.Deps
	log   *slog.Logger
}

func New(files *Files, d *core.Deps) *Site { return &Site{files, d, d.Log} }

func (s *Site) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	path := r.URL.EscapedPath() // 不解碼，和入口檢查看到的一樣
	f, to := s.files.byURL[asSent.Replace(path)], redirects[path]
	switch {
	case f == nil && to == "" && path != authorizePath:
		s.notFound(w, r, path)
	case r.Method != http.MethodGet && r.Method != http.MethodHead:
		w.Header().Set("Allow", "GET, HEAD")
		s.reply(w, r, httpapi.Bytes(http.StatusMethodNotAllowed, "text/plain; charset=utf-8", []byte("Method Not Allowed")))
	case to != "":
		w.Header().Set("Location", to)
		w.Header().Set("Cache-Control", shared)
		w.WriteHeader(http.StatusTemporaryRedirect)
	case path == authorizePath:
		s.authorize(w, r)
	default:
		if err := s.allow(r, f, path); err != nil {
			s.refuse(w, r, err)
			return
		}
		s.send(w, r, f)
	}
}

func (s *Site) notFound(w http.ResponseWriter, r *http.Request, path string) {
	resp := httpapi.Bytes(http.StatusNotFound, "text/plain; charset=utf-8", []byte("Not Found"))
	if !strings.HasPrefix(path, "/_next/static/") {
		body, err := fs.ReadFile(s.files.root, s.files.missing.name)
		if err != nil {
			s.refuse(w, r, err)
			return
		}
		resp = httpapi.Bytes(http.StatusNotFound, s.files.missing.kind, body)
	}
	s.reply(w, r, resp)
}

// allow 檢查能不能看這個檔案，不能時回傳轉到登入頁的錯誤。
func (s *Site) allow(r *http.Request, f *file, path string) error {
	if f.page == "/" && httpapi.CookieValue(r.Header, auth.CookieName) != "" {
		return redirect("/dashboard") // 與 app/page.tsx 相同，只看有沒有 Cookie，有沒有效由下一頁檢查
	}
	if _, public := publicPages[f.page]; public || f.page == "" && isPublicFile(path) {
		return nil
	}
	returnTo := httpapi.SettingsReturn(f.page, r.URL.Query())
	if f.page == ledgersPage {
		returnTo = inviteReturn(r)
	}
	_, err := s.signedIn(r, returnTo)
	return err
}

func (s *Site) signedIn(r *http.Request, returnTo string) (auth.PageUser, error) {
	if ready := s.d.Access.Ready; ready != nil {
		if err := ready(); err != nil {
			return auth.PageUser{}, err
		}
	}
	return s.d.Auth.RequirePage(r, returnTo)
}

func isPublicFile(path string) bool {
	return slices.Contains(publicFiles, path) ||
		slices.ContainsFunc(publicPrefixes, func(prefix string) bool { return strings.HasPrefix(path, prefix) })
}

var inviteToken = regexp.MustCompile(`^[A-Fa-f0-9]{64}$`)

// inviteReturn 對應 requireLedgerSettingsAuth：登入後回到同一份共用帳本邀請。
// 擁有者自己傳的網址沒有權杖，只有 invited=1，登入後由那一頁列出這個帳號收到的邀請。
func inviteReturn(r *http.Request) string {
	query := r.URL.Query()
	if token := query.Get("invite"); inviteToken.MatchString(token) {
		return ledgersPage + "?invite=" + strings.ToLower(token)
	}
	if query.Get("invited") == "1" {
		return ledgersPage + "?invited=1"
	}
	return ledgersPage
}

func redirect(to string) error {
	return &httpapi.RejectError{Response: &httpapi.Response{
		Status: http.StatusTemporaryRedirect, Header: http.Header{"Location": {to}},
	}}
}

// send 送出檔案。頁面自己處理，其他檔案交給標準庫，才支援 Range。
func (s *Site) send(w http.ResponseWriter, r *http.Request, f *file) {
	var zipped []byte
	if f.compressible() {
		w.Header().Add("Vary", "Accept-Encoding")
		if f.size >= 1024 && (f.page != "" || r.Header.Get("Range") == "") && httpapi.AcceptsGzip(r) {
			var err error
			if zipped, err = f.zipped(); err != nil {
				s.refuse(w, r, err)
				return
			}
		}
	}
	in, err := s.files.root.Open(f.name)
	if err != nil {
		s.refuse(w, r, err)
		return
	}
	defer func() { _ = in.Close() }()
	content, size := in.(io.ReadSeeker), f.size // os.DirFS 的檔案都可以移動位置
	if zipped != nil {
		content, size = bytes.NewReader(zipped), len(zipped)
	}
	h := w.Header()
	setDefault(h, "Content-Type", f.kind)
	if zipped != nil {
		h.Set("Content-Encoding", "gzip")
		h.Set("Content-Length", strconv.Itoa(size)) // 有 Content-Encoding 時標準庫不會填
	}
	if f.page == "" {
		h.Set("Etag", f.etag)
		// 入口的 /public/ 快取規則不能覆蓋需要登入的檔案。
		if cache := assetCache(f.name); cache == private || h.Get("Cache-Control") == "" {
			h.Set("Cache-Control", cache)
		}
		http.ServeContent(w, r, f.name, f.modified, content)
		return
	}
	cache := publicPages[f.page]
	if cache == "" {
		cache = private
	}
	h.Set("Cache-Control", cache)
	if f.page == ledgersPage || f.page == "/login" {
		// 網址可能帶著邀請的權杖，不要跟著 Referer 留在代理伺服器的紀錄裡。
		// 頁面自己也有寫，但瀏覽器讀到那一行以前，已經用完整網址要了幾十個檔案。
		h.Set("Referrer-Policy", "strict-origin")
	}
	if cache == shared { // 其他頁面禁止儲存，瀏覽器不會拿 ETag 回來問
		h.Set("Etag", f.etag)
		if matches(httpapi.Header(r.Header, "If-None-Match"), f.etag) {
			for _, name := range []string{"Content-Type", "Content-Encoding", "Content-Length"} {
				h.Del(name)
			}
			w.WriteHeader(http.StatusNotModified)
			return
		}
	}
	h.Set("Content-Length", strconv.Itoa(size))
	if r.Method == http.MethodGet {
		_, _ = io.Copy(w, content) // 使用者離開時才會失敗
	}
}

// setDefault 保留 httpapi.Entry 依 next.config.ts 設好的標頭。
func setDefault(h http.Header, name, value string) {
	if h.Get(name) == "" {
		h.Set(name, value)
	}
}

func assetCache(name string) string {
	switch {
	case !isPublicFile("/" + name): // 沒有列為公開的檔案要登入才看得到，不能留在共用的快取
		return private
	case name == "favicon.ico":
		return "public, max-age=0, must-revalidate"
	}
	return "public, max-age=0"
}

// matches 對應 If-None-Match 的弱比對。
func matches(header, etag string) bool {
	for item := range strings.SplitSeq(header, ",") {
		item = strings.TrimSpace(item)
		if item == "*" || strings.TrimPrefix(item, "W/") == strings.TrimPrefix(etag, "W/") {
			return true
		}
	}
	return false
}

// authorize 對應 app/oauth/authorize/page.tsx。內容由 mcpauth 決定，這裡只負責畫面。
func (s *Site) authorize(w http.ResponseWriter, r *http.Request) {
	page, err := mcpauth.From(s.d).AuthorizePage(r, func(returnTo string) (auth.PageUser, error) { return s.signedIn(r, returnTo) })
	if err != nil {
		s.refuse(w, r, err)
		return
	}
	resp, err := s.render(http.StatusOK, "authorize.html", page)
	if err != nil {
		s.refuse(w, r, err)
		return
	}
	s.reply(w, r, resp)
}
