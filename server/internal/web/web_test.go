package web

import (
	"io/fs"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"testing/fstest"
)

func TestSite(t *testing.T) {
	var files fs.FS = fstest.MapFS{
		"index.html":                     {Data: []byte("Home")},
		"404.html":                       {Data: []byte("Missing")},
		"finance/goals.html":             {Data: []byte("Goals")},
		"finance/goals.txt":              {Data: []byte("Data")},
		"finance/goals/__next._tree.txt": {Data: []byte("Tree")},
	}
	if out := os.Getenv("TEST_NEXT_OUT"); out != "" {
		files = os.DirFS(out)
	}
	s := &Site{
		Files:     files,
		Protected: func(p string) bool { return strings.HasPrefix(p, "/finance/") },
		SignedIn:  func(r *http.Request) bool { return r.Header.Get("Cookie") == "authToken=ok" },
		Redirects: map[string]string{"/old": "/finance/goals"},
	}
	for _, c := range []struct {
		path, cookie string
		code         int
		location     string
	}{
		{"/", "", 200, ""},
		{"/old", "", 307, "/finance/goals"},
		{"/finance/goals", "", 307, "/login"},
		{"/finance/goals.html", "", 307, "/login"},
		{"/finance/goals.txt", "", 307, "/login"},
		{"/finance/goals/__next._tree.txt", "", 307, "/login"},
		{"/finance/../finance/goals", "", 307, "/login"},
		{"/finance/goals/", "", 307, "/login"},
		{"/finance/goals", "authToken=ok", 200, ""},
		{"/finance/goals.txt", "authToken=ok", 200, ""},
		{"/finance", "authToken=ok", 404, ""},
		{"/../../etc/passwd", "", 404, ""},
	} {
		r := httptest.NewRequest("GET", "/", nil)
		r.URL.Path = c.path
		if c.cookie != "" {
			r.Header.Set("Cookie", c.cookie)
		}
		w := httptest.NewRecorder()
		s.ServeHTTP(w, r)
		if w.Code != c.code || w.Header().Get("Location") != c.location {
			t.Errorf("%s cookie=%q → %d %s，應為 %d %s", c.path, c.cookie, w.Code, w.Header().Get("Location"), c.code, c.location)
		}
	}
}
