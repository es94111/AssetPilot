package web_test

import (
	"net/http"
	"os"
	"regexp"
	"strings"
	"testing"
)

// 新的 Service Worker 不收轉址、private 與 no-store。安裝時要存的每個檔案，正式模式都不能踩到。
func TestReviewShellAssetsAreCacheable(t *testing.T) {
	code, err := os.ReadFile(repo + "/public/sw.js")
	if err != nil {
		t.Fatal(err)
	}
	_, list, _ := strings.Cut(string(code), "const SHELL_ASSETS = [")
	list, _, _ = strings.Cut(list, "]")
	assets := []string{"/offline"}
	files := map[string]string{}
	for _, m := range regexp.MustCompile(`'(/[^']+)'`).FindAllStringSubmatch(list, -1) {
		assets, files[m[1][1:]] = append(assets, m[1]), "x"
	}
	if len(assets) != 8 {
		t.Fatal(assets)
	}
	s := newSite(t, export(t, []string{"/offline"}, files))
	refused := regexp.MustCompile(`(?i)(?:^|,)\s*(?:private|no-store)\b`)
	for _, token := range []string{"", s.signIn(t)} {
		for _, path := range append(assets, "/_next/static/chunks/abc.js") {
			w := s.do("GET", path, token)
			if cache := w.Header().Get("Cache-Control"); w.Code != http.StatusOK || refused.MatchString(cache) || w.Header().Get("Vary") == "*" {
				t.Errorf("%s 得到 %d %q，Service Worker 不會存", path, w.Code, cache)
			}
		}
	}
}
