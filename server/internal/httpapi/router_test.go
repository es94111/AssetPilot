package httpapi

import (
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"testing"
	"time"
)

func TestRouterAndProxy(t *testing.T) {
	legacy := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if _, err := fmt.Fprintf(w, "next %s host=%s xff=%q proto=%q", r.URL.RequestURI(), r.Host, r.Header.Values("X-Forwarded-For"), r.Header.Get("X-Forwarded-Proto")); err != nil {
			t.Error(err)
		}
	}))
	defer legacy.Close()
	target, _ := url.Parse(legacy.URL)
	rt := NewRouter("accounts", LegacyProxy(target))
	goHandler := func(w http.ResponseWriter, r *http.Request) {
		if _, err := fmt.Fprint(w, "go "+r.PathValue("id")); err != nil {
			t.Error(err)
		}
	}
	rt.Handle("accounts", "GET /api/accounts/{id}", goHandler)
	rt.Handle("budgets", "GET /api/budgets", goHandler)
	rt.Forward("GET /api/accounts/export")
	front := httptest.NewServer(rt)
	defer front.Close()

	do := func(method, path string, h map[string]string) string {
		req, _ := http.NewRequest(method, front.URL+path, nil)
		req.Host = "asset.example.com"
		for k, v := range h {
			req.Header.Set(k, v)
		}
		res, err := http.DefaultClient.Do(req)
		if err != nil {
			t.Fatal(err)
		}
		defer func() {
			if err := res.Body.Close(); err != nil {
				t.Error(err)
			}
		}()
		b, err := io.ReadAll(res.Body)
		if err != nil {
			t.Fatal(err)
		}
		return string(b)
	}
	for _, c := range []struct{ name, got, want string }{
		{"已開啟的群組走 Go", do("GET", "/api/accounts/7", nil), "go 7"},
		{"未開啟的群組走 Next", do("GET", "/api/budgets?a=1&b=%2F", nil), `next /api/budgets?a=1&b=%2F host=asset.example.com xff=["127.0.0.1"] proto=""`},
		{"還沒搬的固定路徑走 Next", do("GET", "/api/accounts/export?a=1", nil), `next /api/accounts/export?a=1 host=asset.example.com xff=["127.0.0.1"] proto=""`},
		{"同路徑不同方法走 Next", do("DELETE", "/api/accounts/7", nil), `next /api/accounts/7 host=asset.example.com xff=["127.0.0.1"] proto=""`},
		{"XFF 不多加一段", do("GET", "/x", map[string]string{"X-Forwarded-For": "1.1.1.1, 203.0.113.7", "X-Forwarded-Proto": "https"}), `next /x host=asset.example.com xff=["1.1.1.1, 203.0.113.7"] proto="https"`},
	} {
		if c.got != c.want {
			t.Errorf("%s\n得到 %s\n應為 %s", c.name, c.got, c.want)
		}
	}
	if o := rt.Owned(); len(o) != 1 {
		t.Errorf("Owned = %v", o)
	}
}

func TestLimiter(t *testing.T) {
	now := time.Unix(0, 0)
	l := NewLimiter(2, time.Minute)
	l.now = func() time.Time { return now }
	for i := 0; i < 2; i++ {
		if !l.Allow("a") {
			t.Fatalf("第 %d 次請求應通過", i+1)
		}
	}
	if l.Allow("a") || !l.Allow("b") {
		t.Fatal("額度計算錯誤")
	}
	now = now.Add(time.Minute + 1)
	if !l.Allow("a") {
		t.Fatal("時間窗過後應恢復")
	}
}
