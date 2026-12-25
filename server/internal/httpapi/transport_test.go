package httpapi

import (
	"bufio"
	"bytes"
	"context"
	"errors"
	"io"
	"log/slog"
	"maps"
	"net"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/noderef"
)

// SEC-06：標頭內容與參考版本的 next.config.ts 相同。
func TestHeadersMatchNextConfig(t *testing.T) {
	b, err := os.ReadFile(filepath.Join(noderef.Dir(t), "next.config.ts"))
	if err != nil {
		t.Fatal(err)
	}
	source := string(b)
	for _, production := range []bool{true, false} {
		for _, rule := range headerRules(production) {
			for _, h := range rule.headers {
				if !strings.Contains(source, "'"+h[0]+"'") {
					t.Errorf("next.config.ts 沒有 %s", h[0])
				}
				for part := range strings.SplitSeq(h[1], "; ") {
					if h[0] != "Content-Security-Policy" {
						part = h[1]
					}
					if !strings.Contains(source, `'`+part+`'`) && !strings.Contains(source, `"`+part+`"`) {
						t.Errorf("%s 的內容不同：%s", h[0], part)
					}
				}
			}
		}
	}
	want := 0
	for _, rule := range headerRules(true) {
		want += len(rule.headers)
	}
	if got := strings.Count(source, "key: '"); got != want {
		t.Errorf("next.config.ts 有 %d 個標頭，這裡對應的是 %d 個", got, want)
	}
}

func TestConfigHeadersByPath(t *testing.T) {
	for _, c := range []struct{ env, path, name, want string }{
		{"", "/api/health", "Strict-Transport-Security", "max-age=31536000; includeSubDomains"},
		{"development", "/api/health", "Strict-Transport-Security", ""},
		{"", "/api/health", "X-Frame-Options", "SAMEORIGIN"},
		{"development", "/api/health", "X-Frame-Options", "SAMEORIGIN"},
		{"", "/api/health", "Cache-Control", ""},
		{"", "/_next/static/a.js", "Cache-Control", "public, max-age=31536000, immutable"},
		{"development", "/_next/static/a.js", "Cache-Control", ""},
		{"", "/icons/a.png", "Cache-Control", "public, max-age=86400, stale-while-revalidate=604800"},
		{"", "/sw.js", "Service-Worker-Allowed", "/"},
		{"", "/manifest.webmanifest", "Content-Type", "application/manifest+json"},
		{"development", "/.well-known/apple-app-site-association", "Content-Type", "application/json"},
		{"", "/.well-known/apple-app-site-association", "Cache-Control", "no-cache, no-store, must-revalidate"},
	} {
		w := newEntry(t, map[string]string{"NODE_ENV": c.env}).do("GET", c.path)
		if got := w.Header().Get(c.name); got != c.want {
			t.Errorf("NODE_ENV=%q %s 的 %s 是 %q，應為 %q", c.env, c.path, c.name, got, c.want)
		}
	}
	dev := newEntry(t, map[string]string{"NODE_ENV": "development"}).do("GET", "/login").Header().Get("Content-Security-Policy")
	prod := newEntry(t, nil).do("GET", "/login").Header().Get("Content-Security-Policy")
	if !strings.Contains(dev, "'unsafe-eval'") || strings.Contains(prod, "'unsafe-eval'") {
		t.Error("只有開發模式可以使用 unsafe-eval")
	}
}

// serveThrough 起一個完整的站：入口 → Router → 假的 Next.js。
func serveThrough(t *testing.T, legacy http.HandlerFunc, register func(*Router)) (base string, log *bytes.Buffer) {
	t.Helper()
	next := httptest.NewServer(legacy)
	t.Cleanup(next.Close)
	target, _ := url.Parse(next.URL)
	rt := NewRouter("all", LegacyProxy(target))
	if register != nil {
		register(rt)
	}
	log = &bytes.Buffer{}
	front := httptest.NewServer(Entry(EntryOptions{Now: time.Now, Log: slog.New(slog.NewJSONHandler(log, nil))})(rt))
	t.Cleanup(front.Close)
	return front.URL, log
}

// 轉送的回應要原封不動：不重複、不補上、不改掉。
func TestForwardedHeadersAreUntouched(t *testing.T) {
	sent := http.Header{"X-Frame-Options": {"DENY"}, "Cache-Control": {"private"}, "Set-Cookie": {"a=1", "b=2"}, "Vary": {"rsc", "Accept-Encoding"}}
	base, _ := serveThrough(t, func(w http.ResponseWriter, _ *http.Request) {
		maps.Copy(w.Header(), sent)
		w.WriteHeader(http.StatusTeapot)
	}, nil)
	res, err := http.Get(base + "/sw.js")
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = res.Body.Close() }()
	got := res.Header.Clone()
	got.Del("Date")
	got.Del("Content-Length")
	if res.StatusCode != http.StatusTeapot || !maps.EqualFunc(got, sent, slices.Equal) {
		t.Errorf("得到 %d %v", res.StatusCode, got)
	}
}

func TestForwardFailureIsAnsweredByGo(t *testing.T) {
	previous := slog.Default()
	slog.SetDefault(slog.New(slog.DiscardHandler))
	defer slog.SetDefault(previous)
	target, _ := url.Parse("http://127.0.0.1:1")
	h := Entry(EntryOptions{Now: time.Now, Log: slog.New(slog.DiscardHandler)})(NewRouter("", LegacyProxy(target)))
	w := httptest.NewRecorder()
	h.ServeHTTP(w, httptest.NewRequest("GET", "/api/health", nil))
	if w.Code != 502 || w.Body.String() != `{"error":"伺服器發生錯誤，請稍後再試"}` || w.Header().Get("X-Frame-Options") != "SAMEORIGIN" {
		t.Errorf("得到 %d %s %v", w.Code, w.Body, w.Header())
	}
}

// FAIL-05：使用者離開時，轉送中的請求與 Go 自己處理的請求都要取消。
func TestClientDisconnectCancelsRequest(t *testing.T) {
	arrived, cancelled := make(chan struct{}, 2), make(chan string, 2)
	wait := func(name string, r *http.Request) {
		_, _ = io.Copy(io.Discard, r.Body)
		arrived <- struct{}{}
		select {
		case <-r.Context().Done():
			cancelled <- name
		case <-time.After(10 * time.Second):
			cancelled <- name + " 沒有取消"
		}
	}
	base, _ := serveThrough(t, func(_ http.ResponseWriter, r *http.Request) { wait("next", r) }, func(rt *Router) {
		rt.API("x", "POST /api/i18n/locale", func(r *http.Request) (*Response, error) {
			wait("go", r)
			return nil, r.Context().Err()
		})
	})
	for _, c := range [][3]string{{"GET", "/login", "next"}, {"POST", "/login", "next"}, {"POST", "/api/i18n/locale", "go"}} {
		ctx, leave := context.WithCancel(t.Context())
		req, _ := http.NewRequestWithContext(ctx, c[0], base+c[1], strings.NewReader("{}"))
		done := make(chan error, 1)
		go func() {
			res, err := http.DefaultClient.Do(req)
			if err == nil {
				_ = res.Body.Close()
			}
			done <- err
		}()
		<-arrived
		leave()
		if err := <-done; !errors.Is(err, context.Canceled) {
			t.Errorf("%v：%v", c, err)
		}
		if got := <-cancelled; got != c[2] {
			t.Errorf("%v 得到 %s", c, got)
		}
	}
}

// 使用者自己離開不是伺服器錯誤，紀錄不能出現 502。
func TestDisconnectIsNotLoggedAsBadGateway(t *testing.T) {
	target, _ := url.Parse("http://127.0.0.1:1")
	var log bytes.Buffer
	h := Entry(EntryOptions{Now: time.Now, Log: slog.New(slog.NewJSONHandler(&log, nil))})(NewRouter("", LegacyProxy(target)))
	ctx, leave := context.WithCancel(t.Context())
	leave()
	defer func() {
		if p := recover(); p != http.ErrAbortHandler { //nolint:errorlint // recover 得到的是 any
			t.Errorf("應中斷連線，得到 %v", p)
		}
		if got := log.String(); strings.Contains(got, `"status":502`) || !strings.Contains(got, "連線中斷") {
			t.Errorf("紀錄：%s", got)
		}
	}()
	h.ServeHTTP(httptest.NewRecorder(), httptest.NewRequest("GET", "/login", nil).WithContext(ctx))
}

// 寫法不標準的查詢參數不能消失，否則 OAuth 的 state 會不見，篩選條件也會失效。
func TestQueryIsKeptIntact(t *testing.T) {
	var forwarded, owned string
	base, _ := serveThrough(t, func(_ http.ResponseWriter, r *http.Request) { forwarded = r.URL.RawQuery }, func(rt *Router) {
		rt.API("test", "GET /owned", func(r *http.Request) (*Response, error) {
			owned = r.URL.Query().Encode()
			return Empty(http.StatusNoContent), nil
		})
	})
	send := func(path string) {
		conn, err := net.Dial("tcp", strings.TrimPrefix(base, "http://"))
		if err != nil {
			t.Fatal(err)
		}
		_, _ = io.WriteString(conn, "GET "+path+" HTTP/1.1\r\nHost: a\r\nConnection: close\r\n\r\n")
		_, _ = io.ReadAll(conn)
		_ = conn.Close()
	}
	for query, parsed := range map[string]string{
		"a=1&b=2": "a=1&b=2", "b=2&a=1": "a=1&b=2", "search=100%&page=2": "page=2&search=100%25",
		"state=a;b&client_id=x": "client_id=x&state=a%3Bb", "ledgerId=shared%&x=1": "ledgerId=shared%25&x=1",
		"q=%zz": "q=%25zz", "q=%E4%B8%AD+%20x": "q=%E4%B8%AD++x", "a=1&a=2&b": "a=1&a=2&b=",
	} {
		forwarded, owned = "沒有送到", "沒有送到"
		send("/login?" + query)
		send("/owned?" + query)
		if forwarded != query {
			t.Errorf("送出 %q，Next.js 收到 %q", query, forwarded)
		}
		if owned != parsed {
			t.Errorf("送出 %q，Go 讀到 %q，應為 %q", query, owned, parsed)
		}
	}
}

// 轉給 Next.js 的內部連線不能經過 HTTP_PROXY，否則登入 Cookie 會送給代理。
// 標準庫只讀一次環境變數，所以另開程序執行。
func TestForwardingIgnoresHTTPProxy(t *testing.T) {
	const child = "ASSETPILOT_TEST_PROXY"
	if os.Getenv(child) == "" {
		cmd := exec.Command(os.Args[0], "-test.run=^TestForwardingIgnoresHTTPProxy$")
		cmd.Env = append(os.Environ(), child+"=1")
		if out, err := cmd.CombinedOutput(); err != nil {
			t.Errorf("%v\n%s", err, out)
		}
		return
	}
	seen := make(chan string, 1)
	proxy := httptest.NewServer(http.HandlerFunc(func(_ http.ResponseWriter, r *http.Request) { seen <- r.Header.Get("Cookie") }))
	defer proxy.Close()
	t.Setenv("HTTP_PROXY", proxy.URL)
	target, _ := url.Parse("http://next.invalid:3001")
	r := httptest.NewRequest("GET", "/dashboard", nil)
	r.Header.Set("Cookie", "authToken=secret")
	LegacyProxy(target).ServeHTTP(httptest.NewRecorder(), r)
	select {
	case got := <-seen:
		t.Errorf("代理收到 %s", got)
	default:
	}
}

// 只送標頭不送內容的連線要在期限後關閉，不能一直留著。
func TestStalledBodyIsClosed(t *testing.T) {
	original := bodyTimeout
	bodyTimeout = 200 * time.Millisecond
	t.Cleanup(func() { bodyTimeout = original }) // 伺服器在這之前就會關閉
	base, _ := serveThrough(t, func(w http.ResponseWriter, r *http.Request) {
		if r.URL.RawQuery == "early" { // Node 自己的期限先到，不等剩下的內容就回應並關閉
			_, _ = io.ReadFull(r.Body, make([]byte, 3)) // 已經送到的要先讀走，否則關閉時會變成強制中斷
			conn, _, err := http.NewResponseController(w).Hijack()
			if err != nil {
				t.Error(err)
				return
			}
			_, _ = io.WriteString(conn, "HTTP/1.1 408 Request Timeout\r\nConnection: close\r\n\r\n")
			_ = conn.Close()
			return
		}
		b, _ := io.ReadAll(r.Body)
		time.Sleep(300 * time.Millisecond)
		_, _ = w.Write(b)
	}, func(rt *Router) {
		rt.API("test", "POST /owned", func(r *http.Request) (*Response, error) {
			b, err := io.ReadAll(r.Body)
			time.Sleep(300 * time.Millisecond) // 收完內容後，處理時間不受期限影響
			return Bytes(http.StatusOK, "text/plain", b), err
		})
	})
	send := func(text string) string {
		conn, err := net.Dial("tcp", strings.TrimPrefix(base, "http://"))
		if err != nil {
			t.Fatal(err)
		}
		defer func() { _ = conn.Close() }()
		_ = conn.SetDeadline(time.Now().Add(5 * time.Second))
		_, _ = io.WriteString(conn, text)
		b, err := io.ReadAll(conn)
		if err != nil {
			t.Errorf("連線沒有關閉：%v", err)
		}
		return string(b)
	}
	const forwarded = "/api/auth/passkey/login"
	for _, path := range []string{"/owned", forwarded, forwarded + "?early"} {
		if got := send("POST " + path + " HTTP/1.1\r\nHost: a\r\nContent-Length: 100\r\n\r\nabc"); !strings.HasPrefix(got, "HTTP/1.1 408 ") {
			t.Errorf("%s 得到 %q", path, got)
		}
	}
	for _, path := range []string{"/owned", forwarded} {
		if got := send("POST " + path + " HTTP/1.1\r\nHost: a\r\nContent-Length: 3\r\nConnection: close\r\n\r\nabc"); !strings.HasPrefix(got, "HTTP/1.1 200 ") || !strings.HasSuffix(got, "abc") {
			t.Errorf("%s 得到 %q", path, got)
		}
	}
	// 沒有登入，由入口直接拒絕。
	// 內容太長時只讀掉前 30 MiB，剩下的不送也要關閉。
	huge := "Content-Length: " + strconv.Itoa(3*maxBody+100) + "\r\n\r\n" + strings.Repeat("x", 3*maxBody)
	for _, rest := range []string{"Content-Length: 100\r\n\r\n", huge} {
		if got := send("POST /api/accounts HTTP/1.1\r\nHost: a\r\n" + rest); got != "" && !strings.HasPrefix(got, "HTTP/1.1 401 ") {
			t.Errorf("得到 %q", got)
		}
	}
}

func TestStreamsAreNotBuffered(t *testing.T) {
	release := make(chan struct{})
	base, _ := serveThrough(t, func(w http.ResponseWriter, _ *http.Request) {
		_, _ = io.WriteString(w, "first\n")
		_ = http.NewResponseController(w).Flush()
		<-release
	}, nil)
	defer close(release)
	res, err := http.Get(base + "/login")
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = res.Body.Close() }()
	if line, err := bufio.NewReader(res.Body).ReadString('\n'); line != "first\n" {
		t.Errorf("得到 %q %v", line, err)
	}
}

// SEC-07：紀錄與錯誤回應不含權杖、Cookie、查詢字串與內部訊息。
func TestAccessLogHasNoSecrets(t *testing.T) {
	e := &entryTest{now: time.Unix(1_800_000_000, 0)}
	inner := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/panic":
			panic("oops")
		case "/late":
			_, _ = io.WriteString(w, "half")
			panic("late")
		case "/abort":
			panic(http.ErrAbortHandler)
		}
		w.WriteHeader(http.StatusCreated)
		_, _ = io.WriteString(w, "12345")
	})
	e.Handler = Entry(EntryOptions{Now: func() time.Time { return e.now }, Log: slog.New(slog.NewJSONHandler(&e.log, nil))})(inner)
	e.do("GET", "/login?code=SECRET1&invite=SECRET2", "Cookie", "authToken=SECRET3", "Authorization", "Bearer SECRET4", "X-Forwarded-For", "203.0.113.55")
	e.do("GET", "/settings/ledgers?invite=SECRET5")
	e.do("GET", "//login?code=SECRET6")
	e.do("GET", "/login%3Fcode=SECRET7")
	e.do("GET", "/login%23SECRET8")
	if got := e.log.String(); strings.Contains(got, "SECRET") || strings.Contains(got, "203.0.113.55") {
		t.Errorf("紀錄含有機密：%s", got)
	}
	if got := e.log.String(); !strings.Contains(got, `"method":"GET","path":"/login","status":201,"bytes":5`) || strings.Count(got, "\n") != 5 {
		t.Errorf("每個請求要有一筆紀錄：%s", got)
	}
	e.log.Reset()
	if w := e.do("GET", "/panic"); w.Code != 500 || w.Body.String() != `{"error":"伺服器發生錯誤，請稍後再試"}` {
		t.Errorf("得到 %d %s", w.Code, w.Body)
	}
	if got := e.log.String(); !strings.Contains(got, `"level":"ERROR"`) || !strings.Contains(got, "oops") {
		t.Errorf("異常要留下紀錄：%s", got)
	}
	for _, path := range []string{"/late", "/abort"} {
		func() {
			defer func() {
				if p := recover(); p != http.ErrAbortHandler { //nolint:errorlint // recover 得到的是 any
					t.Errorf("%s 應中斷連線，得到 %v", path, p)
				}
			}()
			e.do("GET", path)
		}()
	}
}

// SEC-09：剛好到上限可以，多一個位元組回 413，處理函式不會執行。不必登入的端點上限是 64 KiB。
func TestBodyLimit(t *testing.T) {
	var got []int
	base, _ := serveThrough(t, func(w http.ResponseWriter, r *http.Request) {
		n, _ := io.Copy(io.Discard, r.Body)
		got = append(got, int(-n))
	}, func(rt *Router) {
		read := func(r *http.Request) (*Response, error) {
			b, err := io.ReadAll(r.Body)
			got = append(got, len(b))
			return Empty(204), err
		}
		for _, path := range []string{"/api/i18n/locale", "/api/v1/transactions", "/monitoring"} {
			rt.API("x", "POST "+path, read)
		}
	})
	for _, c := range []struct {
		path    string
		size    int
		chunked bool
		status  int
		seen    []int
	}{
		{"/api/v1/transactions", maxBody, false, 204, []int{maxBody}},
		{"/api/v1/transactions", maxBody, true, 204, []int{maxBody}},
		{"/api/v1/transactions", maxBody + 1, false, 413, nil},
		{"/api/v1/transactions", maxBody + 1, true, 413, nil},
		{"/api/v1/transactions", 2 * maxBody, false, 413, nil},
		{"/api/i18n/locale", openBody, true, 204, []int{openBody}},
		{"/api/i18n/locale", openBody + 1, false, 413, nil},
		{"/api/i18n/locale", openBody + 1, true, 413, nil},
		{"/api/i18n/locale", 0, false, 204, []int{0}},
		{"/monitoring", maxBody + 1, false, 204, []int{maxBody + 1}},
		{"/api/accounts", 2 * maxBody, false, 401, nil},          // 被入口擋下時也要收得到訊息
		{"/login", maxBody + 1, false, 200, []int{-maxBody - 1}}, // 轉送的請求維持由 Next.js 決定
	} {
		got = nil
		var body io.Reader = bytes.NewReader(make([]byte, c.size))
		if c.chunked {
			body = io.MultiReader(body) // 隱藏長度，改用 chunked 傳送
		}
		res, err := http.Post(base+c.path, "application/json", body)
		if err != nil {
			t.Errorf("%+v：%v", c, err)
			continue
		}
		b, _ := io.ReadAll(res.Body)
		_ = res.Body.Close()
		if res.StatusCode != c.status || !slices.Equal(got, c.seen) {
			t.Errorf("%s %d 位元組（chunked=%v）得到 %d，處理函式讀到 %v", c.path, c.size, c.chunked, res.StatusCode, got)
		}
		if c.status == 413 && string(b) != `{"error":"請求內容過大"}` {
			t.Errorf("得到 %s", b)
		}
	}
}

// 備份檔可以超過 10 MiB，由處理函式自己讀。沒有權限而沒讀完時，也要收得到訊息。
func TestBackupUploadIsStreamed(t *testing.T) {
	const size = maxBody + 5<<20
	base, _ := serveThrough(t, func(http.ResponseWriter, *http.Request) {}, func(rt *Router) {
		rt.API("x", "POST /api/database/import", func(*http.Request) (*Response, error) { return nil, Reject(403, "需要管理員權限") })
		rt.API("x", "POST /api/account/data-bundle", func(r *http.Request) (*Response, error) {
			n, err := io.Copy(io.Discard, r.Body)
			if n != size {
				t.Errorf("只讀到 %d 位元組", n)
			}
			return Empty(204), err
		})
	})
	for path, status := range map[string]int{"/api/database/import": 403, "/api/account/data-bundle": 204} {
		r, _ := http.NewRequest("POST", base+path, bytes.NewReader(make([]byte, size)))
		r.Header.Set("Cookie", "authToken=x")
		r.Header.Set("Origin", base)
		res, err := http.DefaultClient.Do(r)
		if err != nil {
			t.Errorf("%s：%v", path, err)
			continue
		}
		_ = res.Body.Close()
		if res.StatusCode != status {
			t.Errorf("%s 得到 %d", path, res.StatusCode)
		}
	}
}

// 很小的 JSON 解析後可能占用幾十倍的記憶體，太多物件或欄位就拒絕。
func TestHeavyJSON(t *testing.T) {
	list := func(item string, n int) string { return "[" + strings.Repeat(item+",", n-1) + item + "]" }
	row := `{"日期":"2026-01-01","類型":"支出","分類":"餐飲","金額":"100","帳戶":"現金","備註":"[{,\\\"[{,"}`
	for name, c := range map[string]struct {
		body string
		want bool
	}{
		"最大的匯入檔": {list(row, maxBody/len(row)), false}, "很多空物件": {list("{}", maxContainers+1), true}, "前面有空白": {" \n\ufeff", false},
		"BOM 之後": {"\ufeff \n" + list("[]", maxContainers+1), true}, "很多數字": {list("1", maxValues+2), true}, "剛好": {list("1", maxValues+1), false},
		"字串裡的括號": {`{"a":"` + strings.Repeat(`[{,\"`, maxContainers) + `"}`, false}, "不是 JSON": {"--x\r\n" + strings.Repeat("{", maxContainers+1), false}, "沒有內容": {"", false},
	} {
		if got := heavy([]byte(c.body)); got != c.want {
			t.Errorf("%s 得到 %v", name, got)
		}
	}
	base, _ := serveThrough(t, func(http.ResponseWriter, *http.Request) {}, func(rt *Router) {
		rt.API("x", "POST /api/v1/transactions", func(*http.Request) (*Response, error) { return Empty(204), nil })
	})
	res, err := http.Post(base+"/api/v1/transactions", "text/plain", strings.NewReader(list("{}", maxContainers+1)))
	if err != nil {
		t.Fatal(err)
	}
	_ = res.Body.Close()
	if res.StatusCode != 413 {
		t.Errorf("得到 %d", res.StatusCode)
	}
}

func TestAbortedUploadDoesNotReachHandler(t *testing.T) {
	reached := make(chan struct{}, 1)
	base, _ := serveThrough(t, func(http.ResponseWriter, *http.Request) {}, func(rt *Router) {
		rt.API("x", "POST /api/i18n/locale", func(*http.Request) (*Response, error) {
			reached <- struct{}{}
			return Empty(204), nil
		})
	})
	conn, err := net.Dial("tcp", strings.TrimPrefix(base, "http://"))
	if err != nil {
		t.Fatal(err)
	}
	_, _ = io.WriteString(conn, "POST /api/i18n/locale HTTP/1.1\r\nHost: a\r\nContent-Length: 100\r\n\r\n{\"locale\"")
	_ = conn.Close()
	select {
	case <-reached:
		t.Error("內容沒有傳完，不應執行處理函式")
	case <-time.After(200 * time.Millisecond):
	}
}

func TestRouterMatchesLiterally(t *testing.T) {
	rt := NewRouter("all", http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) { _, _ = io.WriteString(w, "next") }))
	ok := func(w http.ResponseWriter, r *http.Request) { _, _ = io.WriteString(w, "go "+r.PathValue("id")) }
	rt.Handle("x", "GET /api/health", ok)
	rt.Handle("x", "GET /api/things/{id}/run", ok)
	h := Entry(EntryOptions{Env: config.Env{}, Now: time.Now, Log: slog.New(slog.DiscardHandler)})(rt)
	for target, want := range map[string]string{
		"/api/health": "go ", "/api/x/../health": "go ", "/api/%68ealth": "next", "/api/HEALTH": "next", "/api/health/x": "next",
		"/api/things/a%2fb/run": "go a/b", "/api/things/%E4%B8%AD/run": "go 中", "/api/things/a/%72un": "next", "/api/%74hings/a/run": "next",
	} {
		r := httptest.NewRequest("GET", target, nil)
		r.Header.Set("Cookie", "authToken=x")
		w := httptest.NewRecorder()
		h.ServeHTTP(w, r)
		if w.Body.String() != want {
			t.Errorf("%s 得到 %d %q，應為 %q", target, w.Code, w.Body, want)
		}
	}
	// 沒有經過 Entry 時也不能出現標準庫的自動轉址。
	for _, target := range []string{"//api/health", "/api/x/../health", "/api/./health"} {
		w := httptest.NewRecorder()
		rt.ServeHTTP(w, httptest.NewRequest("GET", target, nil))
		if w.Code != 200 || w.Body.String() != "next" {
			t.Errorf("%s 得到 %d %s", target, w.Code, w.Header().Get("Location"))
		}
	}
}
