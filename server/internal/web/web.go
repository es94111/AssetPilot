// Package web 送出 Next.js 靜態匯出的網頁。
package web

import (
	"io/fs"
	"net/http"
	"path"
	"strings"
)

type Site struct {
	Files     fs.FS                      // Next 匯出的 out/ 內容
	Protected func(page string) bool     // 這一頁需不需要登入
	SignedIn  func(r *http.Request) bool // 完整檢查 JWT、token_version 與 login_sessions
	Redirects map[string]string          // 舊網址，例如 /accounts → /finance/accounts
}

func (s *Site) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet && r.Method != http.MethodHead {
		http.Error(w, "Method Not Allowed", http.StatusMethodNotAllowed)
		return
	}
	p := path.Clean("/" + r.URL.Path)
	if to, ok := s.Redirects[p]; ok {
		// nosemgrep: go.lang.security.injection.open-redirect.open-redirect -- to 取自伺服器內固定的舊網址表，不是請求內容
		http.Redirect(w, r, to, http.StatusTemporaryRedirect)
		return
	}
	if strings.HasPrefix(p, "/_next/static/") {
		w.Header().Set("Cache-Control", "public, max-age=31536000, immutable")
	} else {
		// 每次都要重新確認，否則登出後按上一頁仍會看到受保護的頁面外框
		w.Header().Set("Cache-Control", "no-cache")
	}
	name, page, ok := s.lookup(p)
	if !ok {
		b, err := fs.ReadFile(s.Files, "404.html")
		if err == nil {
			w.Header().Set("Content-Type", "text/html; charset=utf-8")
		}
		w.WriteHeader(http.StatusNotFound)
		if err == nil {
			// nosemgrep: go.lang.security.audit.xss.no-direct-write-to-responsewriter.no-direct-write-to-responsewriter -- b 是建置產生的 404.html，不含請求內容
			_, _ = w.Write(b)
		}
		return
	}
	if s.Protected(page) && !s.SignedIn(r) {
		http.Redirect(w, r, "/login", http.StatusTemporaryRedirect)
		return
	}
	http.ServeFileFS(w, r, s.Files, name)
}

// lookup 把網址對應到檔案，並回傳它屬於哪一頁。
// Next 每一頁會產生 a.html、a.txt 和 a/__next.*.txt；站內切換頁面抓的是 .txt，
// 所以 .txt 必須和 .html 用同一套登入檢查。
func (s *Site) lookup(p string) (name, page string, ok bool) {
	rel := strings.TrimPrefix(p, "/")
	if rel == "" {
		rel = "index"
	}
	if s.isFile(rel + ".html") {
		return rel + ".html", p, true
	}
	if !s.isFile(rel) {
		return "", "", false
	}
	page = p
	switch dir, base := path.Split(p); {
	case strings.HasPrefix(base, "__next."):
		page = path.Clean(dir)
	case strings.HasSuffix(base, ".html"), strings.HasSuffix(base, ".txt"):
		page = strings.TrimSuffix(strings.TrimSuffix(p, ".html"), ".txt")
	}
	return rel, page, true
}

func (s *Site) isFile(name string) bool {
	fi, err := fs.Stat(s.Files, name)
	return err == nil && !fi.IsDir()
}
