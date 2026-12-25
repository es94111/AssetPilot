package web

import (
	"net/http/httptest"
	"testing"
	"testing/fstest"
)

// 入口依網址設定快取，但最後必須以檔案是否允許公開為準。
func TestFileCacheRespectsAccess(t *testing.T) {
	const immutable = "public, max-age=31536000, immutable"
	for name, want := range map[string]string{"public/notes.json": private, "_next/static/data.json": immutable} {
		body := []byte("{}")
		s := Site{files: &Files{root: fstest.MapFS{name: {Data: body}}}}
		f := &file{name: name, kind: "application/json", size: len(body)}
		for _, method := range []string{"GET", "HEAD"} {
			w := httptest.NewRecorder()
			w.Header().Set("Cache-Control", immutable)
			s.send(w, httptest.NewRequest(method, "/"+name, nil), f)
			if got := w.Result().Header.Get("Cache-Control"); w.Code != 200 || got != want {
				t.Errorf("%s %s 得到 %d %q，預期 200 %q", method, name, w.Code, got, want)
			}
		}
	}
}
