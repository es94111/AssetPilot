package httpapi

import (
	"compress/gzip"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"testing"
)

func TestCompress(t *testing.T) {
	long := strings.Repeat("帳本", 400)
	for _, c := range []struct {
		name, accept, kind, body string
		gzip, vary               bool
	}{
		{"JSON", "gzip, deflate, br", "application/json", long, true, true},
		{"CSV", "deflate;q=0.5, GZIP;q=0.8", "text/csv; charset=utf-8", long, true, true},
		{"任何方式", "*", "application/problem+json", long, true, true},
		{"用戶端不接受", "", "application/json", long, false, true},
		{"明確拒絕", "gzip;q=0", "application/json", long, false, true},
		{"接受其他方式但拒絕 gzip", "*, gzip;q=0", "application/json", long, false, true},
		{"拒絕其他方式但接受 gzip", "*;q=0, gzip", "application/json", long, true, true},
		{"太短", "gzip", "application/json", "{}", false, false},
		{"圖片", "gzip", "image/png", long, false, false},
	} {
		w := httptest.NewRecorder()
		r := httptest.NewRequest("GET", "/", nil)
		r.Header.Set("Accept-Encoding", c.accept)
		original := Bytes(200, c.kind, []byte(c.body))
		original.Header.Set("Content-Length", strconv.Itoa(len(c.body)))
		Serve(slog.New(slog.DiscardHandler), func(*http.Request) (*Response, error) { return original, nil })(w, r)
		if got := w.Header().Get("Content-Encoding") == "gzip"; got != c.gzip {
			t.Errorf("%s：有壓縮 = %v", c.name, got)
		}
		if got := w.Header().Get("Vary") == "Accept-Encoding"; got != c.vary {
			t.Errorf("%s：Vary = %q", c.name, w.Header().Get("Vary"))
		}
		if got := w.Header().Get("Content-Length"); (got == "") != c.gzip {
			t.Errorf("%s：Content-Length = %q，壓縮後要拿掉原本的長度", c.name, got)
		}
		var body io.Reader = w.Body
		if c.gzip {
			zr, err := gzip.NewReader(w.Body)
			if err != nil {
				t.Fatal(err)
			}
			body = zr
		}
		if b, err := io.ReadAll(body); err != nil || string(b) != c.body {
			t.Errorf("%s：內容不同 %v", c.name, err)
		}
		if string(original.Body) != c.body || original.Header.Get("Content-Encoding") != "" {
			t.Errorf("%s：不能改到處理函式回傳的內容，它可能被快取", c.name)
		}
	}
}
