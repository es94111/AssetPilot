package publicapi

import (
	"bytes"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

// 對應 tests/lib/sentryPrivacy.test.ts 的通道部分，狀態碼取自 Next.js 的實際回應。
func TestTunnel(t *testing.T) {
	var got *http.Request
	var payload string
	reply := func(w http.ResponseWriter) { w.Header()["Content-Type"] = nil; w.WriteHeader(202) }
	sentry := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		b, _ := io.ReadAll(r.Body)
		got, payload = r, string(b)
		reply(w)
	}))
	defer sentry.Close()
	host := strings.TrimPrefix(sentry.URL, "http://")
	d := deps(map[string]string{"SENTRY_DSN": " http://key:old-secret@" + host + "/sub/456 "}, nil)
	d.HTTP = sentry.Client()
	h := site(d)
	envelope := `{"dsn":"http://key@` + host + `/sub/456"}` + "\n{}\n{}"

	r := httptest.NewRequest("POST", "/monitoring", strings.NewReader(envelope))
	for name, value := range map[string]string{
		"User-Agent": "TestBrowser/1.0", "Origin": "https://asset.example", "Sec-Ch-Ua": `"Chromium"`, "Referer": "https://asset.example/x?q=secret",
		"X-Forwarded-For": "203.0.113.9", "X-Real-Ip": "203.0.113.9", "Cf-Connecting-Ip": "203.0.113.9", "Cookie": "authToken=secret", "Authorization": "Bearer secret",
	} {
		r.Header.Set(name, value)
	}
	w := httptest.NewRecorder()
	h.ServeHTTP(w, r)
	if w.Code != 202 || w.Body.Len() != 0 || len(w.Header()["Content-Type"]) != 0 || payload != envelope {
		t.Fatalf("%d %s %v", w.Code, w.Body, w.Header())
	}
	if got.URL.Path != "/sub/api/456/envelope/" || got.URL.RawQuery != "sentry_key=key&sentry_version=7&sentry_client=assetpilot-tunnel" {
		t.Errorf("送到 %s", got.URL)
	}
	if got.UserAgent() != "TestBrowser/1.0" || got.Header.Get("Origin") == "" || got.Header.Get("Content-Type") != "application/x-sentry-envelope" {
		t.Errorf("%v", got.Header)
	}
	for _, name := range []string{"Referer", "X-Forwarded-For", "X-Real-Ip", "Cf-Connecting-Ip", "Cookie", "Authorization"} {
		if got.Header.Get(name) != "" {
			t.Errorf("不應轉送 %s", name)
		}
	}

	reply = func(w http.ResponseWriter) {
		w.Header().Set("Content-Type", "application/json")
		w.Header().Set("Retry-After", "60")
		w.Header().Set("X-Sentry-Rate-Limits", "60::")
		w.Header().Set("Set-Cookie", "tracker=1")
		w.WriteHeader(429)
		_, _ = io.WriteString(w, "{}")
	}
	w = do(h, "POST", "/monitoring", "", envelope)
	if w.Code != 429 || w.Body.String() != "{}" || w.Header().Get("Retry-After") != "60" || w.Header().Get("X-Sentry-Rate-Limits") != "60::" ||
		w.Header().Get("Set-Cookie") != "" || w.Header().Get("Content-Type") != "application/json" {
		t.Errorf("%d %s %v", w.Code, w.Body, w.Header())
	}

	got = nil
	check := func(name string, h http.Handler, r *http.Request, status int, body string) {
		t.Helper()
		w := httptest.NewRecorder()
		h.ServeHTTP(w, r)
		if w.Code != status || w.Body.String() != body || w.Header().Get("Content-Type") != "text/plain;charset=UTF-8" || got != nil {
			t.Errorf("%s 得到 %d %s", name, w.Code, w.Body)
		}
	}
	post := func(body string) *http.Request {
		return httptest.NewRequest("POST", "/monitoring", strings.NewReader(body))
	}
	chunked := post(envelope)
	chunked.ContentLength = -1
	huge := post("")
	huge.ContentLength = tunnelMaxBytes + 1
	check("沒有設定", site(deps(nil, nil)), post(envelope), 404, "Not found")
	check("空內容", h, post(""), 411, "Length required")
	check("沒說長度", h, chunked, 411, "Length required")
	check("太大", h, huge, 413, "Payload too large")
	check("別人的專案", h, post(`{"dsn":"https://k@o1.ingest.sentry.io/1"}`), 403, "DSN not allowed")
	check("帶著密碼", h, post(`{"dsn":"http://key:old-secret@`+host+`/sub/456"}`), 403, "DSN not allowed")
	check("不是 JSON", h, post("not json"), 403, "DSN not allowed")
	check("DSN 沒有專案編號", site(deps(map[string]string{"SENTRY_DSN": "https://k@x.example/"}, nil)), post(`{"dsn":"https://k@x.example/"}`), 500, "Tunnel not configured")
	check("連不上", site(deps(map[string]string{"SENTRY_DSN": "https://k@x.example/1"}, nil)), post(`{"dsn":"https://k@x.example/1"}`), 502, "Failed to forward envelope")
}

// 內容很大時也要收得到狀態碼，不能變成連線中斷。
func TestTunnelRejectsLargeBodyCleanly(t *testing.T) {
	for dsn, want := range map[string]int{"": 404, "https://k@x.example/1": 413} {
		server := httptest.NewServer(site(deps(map[string]string{"SENTRY_DSN": dsn}, nil)))
		res, err := http.Post(server.URL+"/monitoring", "text/plain", bytes.NewReader(make([]byte, tunnelMaxBytes+1)))
		if err != nil {
			t.Errorf("DSN=%q：%v", dsn, err)
		} else {
			if _ = res.Body.Close(); res.StatusCode != want {
				t.Errorf("DSN=%q 得到 %d，應為 %d", dsn, res.StatusCode, want)
			}
		}
		server.Close()
	}
}

// 其餘內容邊收邊送：Sentry 收到第一行之後，瀏覽器才送出剩下的部分。全部讀完才轉送的話會卡住。
func TestTunnelStreams(t *testing.T) {
	arrived, payload := make(chan struct{}), ""
	sentry := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		first := make([]byte, 1)
		_, _ = io.ReadFull(r.Body, first)
		close(arrived)
		rest, _ := io.ReadAll(r.Body)
		payload = string(first) + string(rest)
	}))
	defer sentry.Close()
	dsn := "http://key@" + strings.TrimPrefix(sentry.URL, "http://") + "/1"
	d := deps(map[string]string{"SENTRY_DSN": dsn}, nil)
	d.HTTP = sentry.Client()
	server := httptest.NewServer(site(d))
	defer server.Close()

	line, rest := `{"dsn":"`+dsn+`"}`+"\n", strings.Repeat("x", 200<<10)
	read, write := io.Pipe()
	go func() {
		_, _ = io.WriteString(write, line+rest[:100<<10])
		select {
		case <-arrived:
			_, _ = io.WriteString(write, rest[100<<10:])
			_ = write.Close()
		case <-time.After(20 * time.Second):
			_ = write.CloseWithError(errors.New("沒有邊收邊送"))
		}
	}()
	r, err := http.NewRequestWithContext(t.Context(), http.MethodPost, server.URL+"/monitoring", read)
	if err != nil {
		t.Fatal(err)
	}
	r.ContentLength = int64(len(line) + len(rest))
	res, err := http.DefaultClient.Do(r)
	if err != nil {
		t.Fatal(err)
	}
	if _ = res.Body.Close(); res.StatusCode != 200 || payload != line+rest {
		t.Errorf("得到 %d，送達 %d 個位元組，應為 %d 個", res.StatusCode, len(payload), len(line+rest))
	}
}

func TestTunnelLimit(t *testing.T) {
	h := site(deps(map[string]string{"SENTRY_DSN": "https://k@x.example/1"}, nil))
	send := func(ip string) *httptest.ResponseRecorder {
		r := httptest.NewRequest("POST", "/monitoring", strings.NewReader("not json"))
		r.RemoteAddr = ip + ":1"
		w := httptest.NewRecorder()
		h.ServeHTTP(w, r)
		return w
	}
	for i := range tunnelPerMinute {
		if w := send("203.0.113.1"); w.Code != 403 {
			t.Fatalf("第 %d 次得到 %d", i+1, w.Code)
		}
	}
	if w := send("203.0.113.1"); w.Code != 429 || w.Header().Get("Retry-After") != "60" {
		t.Errorf("超過上限得到 %d %v", w.Code, w.Header())
	}
	if w := send("203.0.113.2"); w.Code != 403 {
		t.Errorf("別的來源不該受影響，得到 %d", w.Code)
	}
}

func TestIngestURL(t *testing.T) {
	const query = "?sentry_key=publickey&sentry_version=7&sentry_client=assetpilot-tunnel"
	for dsn, want := range map[string]string{
		"https://publickey@o123.ingest.de.sentry.io/456":  "https://o123.ingest.de.sentry.io/api/456/envelope/" + query,
		"https://publickey@sentry.example.com/sentry/456": "https://sentry.example.com/sentry/api/456/envelope/" + query,
		"not-a-dsn": "", "https://o123.ingest.de.sentry.io/456": "", "https://k@h.example/abc": "", "https://k@h.example/": "",
	} {
		if got := ingestURL(dsn); got != want {
			t.Errorf("%s 得到 %s", dsn, got)
		}
	}
}

func TestSentryConfig(t *testing.T) {
	for _, c := range []struct {
		env  map[string]string
		want string
	}{
		{map[string]string{"SENTRY_DSN": " https://k:s@127.0.0.1:1/9 ", "SENTRY_TRACES_SAMPLE_RATE": "2", "SENTRY_ENVIRONMENT": "x"}, `{"dsn":"https://k@127.0.0.1:1/9","environment":"x","tracesSampleRate":1}`},
		{map[string]string{"SENTRY_DSN": "nonsense", "NODE_ENV": "test", "SENTRY_TRACES_SAMPLE_RATE": "abc"}, `{"dsn":"nonsense","environment":"test","tracesSampleRate":0.1}`},
		{map[string]string{"SENTRY_DSN": "  ", "SENTRY_TRACES_SAMPLE_RATE": " 0.25 "}, `{"dsn":null,"environment":"production","tracesSampleRate":0.25}`},
		{map[string]string{"SENTRY_DSN": "HTTPS://K@Sentry.Example:443", "SENTRY_TRACES_SAMPLE_RATE": "-1"}, `{"dsn":"https://K@sentry.example/","environment":"production","tracesSampleRate":0}`},
		{map[string]string{"SENTRY_DSN": "https://:s@h.example/1"}, `{"dsn":"https://h.example/1","environment":"production","tracesSampleRate":0.1}`},
		{map[string]string{"SENTRY_TRACES_SAMPLE_RATE": "Infinity"}, `{"dsn":null,"environment":"production","tracesSampleRate":0.1}`},
	} {
		w := do(site(deps(c.env, nil)), "GET", "/api/sentry-config", "", "")
		if w.Body.String() != c.want {
			t.Errorf("%v\n得到 %s\n應為 %s", c.env, w.Body, c.want)
		}
	}
}
