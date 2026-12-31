package httpapi

import (
	"bytes"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/x509"
	"encoding/pem"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/noderef"
)

type entryTest struct {
	http.Handler
	now    time.Time
	log    bytes.Buffer
	passed int
}

// newEntry 建立入口。通過檢查的請求回 200 和內層看到的路徑。
func newEntry(t *testing.T, env map[string]string) *entryTest {
	t.Helper()
	e := &entryTest{now: time.Unix(1_800_000_000, 0)}
	e.Handler = Entry(EntryOptions{
		Env: config.FromMap(env), Now: func() time.Time { return e.now },
		Log: slog.New(slog.NewJSONHandler(&e.log, nil)),
	})(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		e.passed++
		_, _ = io.WriteString(w, "pass "+r.URL.EscapedPath())
	}))
	return e
}

func (e *entryTest) do(method, target string, headers ...string) *httptest.ResponseRecorder {
	r := httptest.NewRequest(method, "/", nil)
	if u, err := url.ParseRequestURI(target); err == nil {
		r.URL = u // 標準庫看不懂的網址在正式環境會先被拒絕
	}
	r.RequestURI, r.Host = target, "a.example"
	for i := 0; i < len(headers); i += 2 {
		if headers[i] == "Host" {
			r.Host = headers[i+1]
			continue
		}
		r.Header.Add(headers[i], headers[i+1])
	}
	w := httptest.NewRecorder()
	e.ServeHTTP(w, r)
	return w
}

// AUTH-01～03。預期值取自 Next.js 16.5.3 正式模式的實際回應。
func TestEntryRequiresCookie(t *testing.T) {
	e := newEntry(t, nil)
	for target, want := range map[string]string{
		"/api/accounts": "401 ", "/api/nope": "401 ", "/api/health%2f": "401 ", "/api/%68ealth": "401 ",
		"/api/external-apis": "401 ", "/api/changelog": "401 ", "/api/system/update-app": "401 ",
		"/dashboard": "307 /login", "/dashboard?a=1": "307 /login", "/dashboardx": "307 /login",
		"/administrator": "307 /login", "/settings/calendar?a=1": "307 /login", "/dashboard#x": "307 /login",

		"/settings/admin":                                             "307 /login?returnTo=%2Fsettings%2Fadmin",
		"/settings/admin.txt?tab=users&_rsc=x":                        "307 /login?returnTo=%2Fsettings%2Fadmin%3Ftab%3Dusers",
		"/settings/admin/__next._tree.txt?tab=backup&returnTo=//evil": "307 /login?returnTo=%2Fsettings%2Fadmin%3Ftab%3Dbackup",
		"/settings/admin?tab=//evil":                                  "307 /login?returnTo=%2Fsettings%2Fadmin",
		"/settings/admin-extra":                                       "307 /login",

		"/settings/account":                                       "307 /login?returnTo=%2Fsettings%2Faccount",
		"/settings/account?open=security":                         "307 /login?returnTo=%2Fsettings%2Faccount%3Fopen%3Dsecurity",
		"/settings/account.txt?open=security&_rsc=x":              "307 /login?returnTo=%2Fsettings%2Faccount%3Fopen%3Dsecurity",
		"/settings/account?appleLinked=1":                         "307 /login?returnTo=%2Fsettings%2Faccount%3FappleLinked%3D1",
		"/settings/account?appleError=wrong_account&open=x&a=1":   "307 /login?returnTo=%2Fsettings%2Faccount%3FappleError%3Dwrong_account",
		"/settings/account?appleError=%3Cb%3E&returnTo=//evil":    "307 /login?returnTo=%2Fsettings%2Faccount",
		"/settings/export/__next._tree.txt?_rsc=x&returnTo=/evil": "307 /login?returnTo=%2Fsettings%2Fexport",

		"/settings/ledgers":                      "307 /login?returnTo=%2Fsettings%2Fledgers",
		"/settings/ledgers?":                     "307 /login?returnTo=%2Fsettings%2Fledgers",
		"/settings/ledgers?invite=abc":           "307 /login?returnTo=%2Fsettings%2Fledgers%3Finvite%3Dabc",
		"/settings/ledgers?invite=abc#frag":      "307 /login?returnTo=%2Fsettings%2Fledgers%3Finvite%3Dabc",
		"/settings/ledgers?invite=abc&_rsc=zz":   "307 /login?returnTo=%2Fsettings%2Fledgers%3Finvite%3Dabc",
		"/settings/ledgers?returnTo=//evil":      "307 /login?returnTo=%2Fsettings%2Fledgers%3FreturnTo%3D%252F%252Fevil",
		"/settings/ledgers?a=%20b&x=%E4%B8%AD":   "307 /login?returnTo=%2Fsettings%2Fledgers%3Fa%3D%2Bb%26x%3D%25E4%25B8%25AD",
		"/settings/ledgers?a=1&a=2&b=3&a=4":      "307 /login?returnTo=%2Fsettings%2Fledgers%3Fa%3D1%26a%3D2%26a%3D4%26b%3D3",
		"/settings/ledgers?x=~!*()'-._":          "307 /login?returnTo=%2Fsettings%2Fledgers%3Fx%3D%257E%2521*%2528%2529%2527-._",
		"/settings/ledgers?&&a=b=c&d&x=%ff&y=%4": "307 /login?returnTo=%2Fsettings%2Fledgers%3Fa%3Db%253Dc%26d%3D%26x%3D%25EF%25BF%25BD%26y%3D%25254",
		"/":                                      "200 ", "/login": "200 ", "/oauth/authorize": "200 ", "/more": "200 ", "/%64ashboard": "200 ", "/api": "200 ",
	} {
		w := e.do("GET", target)
		if got := strings.Join([]string{w.Result().Status[:3], w.Header().Get("Location")}, " "); got != want {
			t.Errorf("%s 得到 %s，應為 %s", target, got, want)
		}
	}
	w := e.do("GET", "/api/accounts")
	if w.Body.String() != `{"error":"請先登入"}` || w.Header().Get("Content-Type") != "application/json" {
		t.Errorf("%s %v", w.Body, w.Header())
	}
	w = e.do("GET", "/dashboard")
	if len(w.Header()["Content-Type"]) > 0 || w.Body.String() != "/login" {
		t.Errorf("轉址的本文是目的網址，沒有 Content-Type：%q %v", w.Body, w.Header())
	}
}

// SEC-01、SEC-02。
func TestEntryCSRF(t *testing.T) {
	const cookie = "authToken=x"
	type c struct {
		name    string
		pass    bool
		headers []string
	}
	run := func(t *testing.T, env map[string]string, cases []c) {
		t.Helper()
		e := newEntry(t, env)
		for i, c := range cases {
			w := e.do("POST", "/api/accounts", append(c.headers, "Cookie", cookie)...)
			want := 200
			if !c.pass {
				want = 403
			}
			if w.Code != want || (!c.pass && w.Body.String() != `{"error":"請求來源不被允許（CSRF 防護）"}`) {
				t.Errorf("%d %s：得到 %d %s，應為 %d", i, c.name, w.Code, w.Body, want)
			}
		}
	}
	t.Run("沒有設定 ALLOWED_ORIGINS", func(t *testing.T) {
		run(t, nil, []c{
			{"沒帶來源", false, nil},
			{"null", false, []string{"Origin", "null"}},
			{"外站", false, []string{"Origin", "http://evil.example"}},
			{"同站", true, []string{"Origin", "http://a.example"}},
			{"協定不同", false, []string{"Origin", "https://a.example"}},
			{"代理是 https", true, []string{"X-Forwarded-Proto", "https", "Origin", "https://a.example"}},
			{"代理是 https 但來源是 http", false, []string{"X-Forwarded-Proto", "https", "Origin", "http://a.example"}},
			{"代理協定有多個", false, []string{"X-Forwarded-Proto", "https,http", "Origin", "https://a.example"}},
			{"採用 X-Forwarded-Host", true, []string{"X-Forwarded-Host", "b.example", "Origin", "http://b.example"}},
			{"有 X-Forwarded-Host 就不看 Host", false, []string{"X-Forwarded-Host", "b.example", "Origin", "http://a.example"}},
			{"改看 Referer", true, []string{"Referer", "http://a.example/x?y"}},
			{"Referer 是外站", false, []string{"Referer", "http://evil.example/a.example"}},
			{"來源大小寫", true, []string{"Origin", "HTTP://A.EXAMPLE"}},
			{"Host 大小寫不轉換", false, []string{"Host", "A.example", "Origin", "http://a.example"}},
			{"Host 帶 80", false, []string{"Host", "a.example:80", "Origin", "http://a.example"}},
			{"來源帶 80", true, []string{"Origin", "http://a.example:80"}},
			{"IPv6", true, []string{"Host", "[::1]:5000", "Origin", "http://[::1]:5000"}},
			{"兩個 Origin", false, []string{"Origin", "http://a.example", "Origin", "http://a.example"}},
			{"重複來源不能被路徑藏起來", false, []string{"Origin", "http://a.example/", "Origin", "https://b.example"}},
			{"合併後的來源", false, []string{"Origin", "http://a.example/, https://b.example"}},
			{"來源不含帳密", false, []string{"Origin", "http://user@a.example"}},
			{"來源不含路徑", false, []string{"Origin", "http://a.example/x"}},
			{"來源不含查詢字串", false, []string{"Origin", "http://a.example?x"}},
			{"Referer 可含逗號", true, []string{"Referer", "http://a.example/x?ids=a,b"}},
			{"帳號欄位假裝同站", false, []string{"Origin", "http://a.example@evil.example"}},
			{"監聽位址", true, []string{"Origin", "http://localhost:3000"}},
			{"Bearer", true, []string{"Authorization", "Bearer x"}},
			{"小寫 bearer", false, []string{"Authorization", "bearer x"}},
		})
	})
	t.Run("有設定 ALLOWED_ORIGINS", func(t *testing.T) {
		run(t, map[string]string{"ALLOWED_ORIGINS": " https://a.example , https://b.example/ ,"}, []c{
			{"在清單內", true, []string{"Origin", "https://a.example"}},
			{"清單優先於 Host", false, []string{"Origin", "http://a.example"}},
			{"原文完全相同", true, []string{"Origin", "https://b.example/"}},
			{"整理後不在清單", false, []string{"Origin", "https://b.example"}},
		})
	})
	e := newEntry(t, nil)
	for _, c := range [][2]string{{"GET", "/api/accounts"}, {"HEAD", "/api/accounts"}, {"OPTIONS", "/api/accounts"}, {"POST", "/api/i18n/locale"}, {"POST", "/finance/transactions"}, {"DELETE", "/api/account/settings/line"}} {
		if w := e.do(c[0], c[1], "Cookie", cookie); w.Code != 200 {
			t.Errorf("%v 不受 CSRF 限制，得到 %d", c, w.Code)
		}
	}
}

func TestCookieValue(t *testing.T) {
	for _, c := range []struct {
		headers []string
		want    string
	}{
		{nil, ""}, {[]string{"authToken="}, ""}, {[]string{"authToken=a; authToken="}, ""},
		{[]string{"authToken=; authToken=a"}, "a"}, {[]string{"authToken"}, "true"},
		{[]string{"authToken=%zz"}, ""}, {[]string{"authToken=a; authToken=%zz"}, "a"},
		{[]string{"authToken=%ff"}, ""}, {[]string{`authToken="a"`}, `"a"`},
		{[]string{"x=1", "authToken=a"}, "a"}, {[]string{"x=1;  authToken=a"}, "a"},
		{[]string{"x=1;authToken=a%20b+c=d"}, "a b+c=d"}, {[]string{"authToken =a"}, ""}, {[]string{"AuthToken=a"}, ""},
	} {
		if got := CookieValue(http.Header{"Cookie": c.headers}, "authToken"); got != c.want {
			t.Errorf("%q 得到 %q，應為 %q", c.headers, got, c.want)
		}
	}
}

// SEC-03：額度、時間窗與文字，以及先後順序。
func TestEntryRateLimits(t *testing.T) {
	const quarter = 15 * time.Minute
	for _, c := range []struct {
		path   string
		max    int
		window time.Duration
		body   string
	}{
		{"/api/auth/login", 20, quarter, `{"error":"登入嘗試次數過多，請 15 分鐘後再試"}`},
		{"/api/auth/passkey/login", 20, quarter, `{"error":"登入嘗試次數過多，請 15 分鐘後再試"}`},
		{"/api/oauth/token", 100, quarter, `{"error":"too_many_requests","error_description":"OAuth 請求過於頻繁，請稍後再試"}`},
		{"/oauth/authorize", 30, quarter, `{"error":"too_many_requests","error_description":"OAuth 授權請求過於頻繁，請稍後再試"}`},
		{"/api/oauth/register", 20, time.Hour, `{"error":"too_many_requests","error_description":"MCP client 註冊請求過於頻繁，請稍後再試"}`},
		{"/api/health", 600, quarter, `{"error":"請求過於頻繁，請稍後再試"}`},
		{"/api/auth/google/state", 600, quarter, `{"error":"請求過於頻繁，請稍後再試"}`},
		{"/api/transactions/receipt-ocr", 600, quarter, `{"error":"請求過於頻繁，請稍後再試"}`},
		{"/api/ledgers/a/members", 600, quarter, `{"error":"請求過於頻繁，請稍後再試"}`},
		{"/api/ledgers/invitations/preview", 30, quarter, `{"error":"請求過於頻繁，請稍後再試"}`},
		{"/api/accounts", 3000, quarter, `{"error":"請求過於頻繁，請稍後再試"}`},
		{"/api/v1/accounts", 3000, quarter, `{"error":"請求過於頻繁，請稍後再試"}`}, // 另有自己的額度
	} {
		e := newEntry(t, nil)
		signedIn := []string{"Cookie", "authToken=x"} // 帶著假的登入，也不能換到比較寬的額度
		for i := range c.max {
			if w := e.do("GET", c.path, signedIn...); w.Code != 200 {
				t.Fatalf("%s 第 %d 次得到 %d", c.path, i+1, w.Code)
			}
		}
		if w := e.do("GET", c.path, signedIn...); w.Code != 429 || w.Body.String() != c.body {
			t.Errorf("%s 第 %d 次得到 %d %s", c.path, c.max+1, w.Code, w.Body)
		}
		if w := e.do("GET", c.path, append(signedIn, "X-Forwarded-For", "203.0.113.9")...); w.Code != 200 { // SEC-05
			t.Errorf("%s 其他來源也被擋：%d", c.path, w.Code)
		}
		e.now = e.now.Add(c.window)
		if w := e.do("GET", c.path, signedIn...); w.Code != 429 {
			t.Errorf("%s 剛好到期仍應擋下，得到 %d", c.path, w.Code)
		}
		e.now = e.now.Add(time.Millisecond)
		if w := e.do("GET", c.path, signedIn...); w.Code != 200 {
			t.Errorf("%s 時間窗過後應恢復，得到 %d", c.path, w.Code)
		}
	}
}

func TestEntryRateLimitOrder(t *testing.T) {
	e := newEntry(t, nil)
	// 被登入限流擋下的請求不消耗全域額度；沒登入、CSRF 失敗的請求會消耗。
	for range 100 {
		e.do("POST", "/api/auth/login")
	}
	for i := range 2980 {
		if w := e.do("GET", "/api/accounts"); w.Code != 401 {
			t.Fatalf("第 %d 次得到 %d", i+1, w.Code)
		}
	}
	if w := e.do("POST", "/api/accounts", "Cookie", "authToken=x"); w.Code != 429 {
		t.Errorf("全域限流要在 CSRF 之前，得到 %d", w.Code)
	}
	if w := e.do("GET", "/dashboard"); w.Code != 307 {
		t.Errorf("頁面不受 API 額度限制，得到 %d", w.Code)
	}
	for _, p := range []string{"/monitoring", "/_next/static/a.js", "/sw.js", "/icons/a.png"} {
		if w := e.do("GET", p); w.Code != 200 {
			t.Errorf("%s 不受任何限制，得到 %d", p, w.Code)
		}
	}
	// 需要轉址的網址還沒進到檢查，不消耗額度。
	fresh := newEntry(t, nil)
	for range 700 {
		fresh.do("GET", "/api/health/")
	}
	if w := fresh.do("GET", "/api/health"); w.Code != 200 {
		t.Errorf("得到 %d", w.Code)
	}
}

// SEC-04：自己填的 X-Forwarded-For 前段不能換取新的額度。
func TestEntryIgnoresForgedForwardedFor(t *testing.T) {
	e := newEntry(t, nil)
	for i := range 21 {
		w := e.do("POST", "/api/auth/login", "X-Forwarded-For", "10.0.0."+string(rune('a'+i))+", 203.0.113.7")
		if want := map[bool]int{true: 200, false: 429}[i < 20]; w.Code != want {
			t.Fatalf("第 %d 次得到 %d，應為 %d", i+1, w.Code, want)
		}
	}
}

func TestEntryLimitIsExactUnderConcurrency(t *testing.T) {
	var passed atomic.Int64
	h := Entry(EntryOptions{Now: time.Now, Log: slog.New(slog.DiscardHandler)})(http.HandlerFunc(func(http.ResponseWriter, *http.Request) { passed.Add(1) }))
	var wg sync.WaitGroup
	for range 20 {
		wg.Go(func() {
			for range 40 {
				h.ServeHTTP(httptest.NewRecorder(), httptest.NewRequest("GET", "/api/health", nil))
			}
		})
	}
	wg.Wait()
	if passed.Load() != 600 {
		t.Errorf("通過 %d 次，應為 600 次", passed.Load())
	}
}

// 清單要和參考版本的 proxy.ts 相同。
func TestEntryListsMatchProxy(t *testing.T) {
	b, err := os.ReadFile(filepath.Join(noderef.Dir(t), "proxy.ts"))
	if err != nil {
		t.Fatal(err)
	}
	comments, quoted := regexp.MustCompile(`(?m)//.*$`), regexp.MustCompile(`'([^']*)'`)
	list := func(name string) []string {
		_, rest, ok := strings.Cut(string(b), "const "+name+" = ")
		block, _, closed := strings.Cut(rest, "];")
		if alt, _, found := strings.Cut(rest, "]);"); found && len(alt) < len(block) {
			block, closed = alt, true
		}
		if !ok || !closed {
			t.Fatalf("proxy.ts 找不到 %s", name)
		}
		var out []string
		for _, m := range quoted.FindAllStringSubmatch(comments.ReplaceAllString(block, ""), -1) {
			out = append(out, m[1])
		}
		return out
	}
	keys := func(m map[string]bool) []string {
		var out []string
		for k := range m {
			out = append(out, k)
		}
		return out
	}
	for name, c := range map[string][2][]string{
		"PUBLIC_PATHS":       {append(list("PUBLIC_PATHS"), "/api/app/notification-capture/parse", "/api/auth/apple/start", "/api/auth/apple/callback", "/api/ledgers/invitations/preview"), keys(publicPaths)},
		"PUBLIC_PREFIXES":    {append(list("PUBLIC_PREFIXES"), list("API_TOKEN_PREFIXES")...), publicPrefixes},
		"SKIP_PREFIXES":      {append(list("SKIP_PREFIXES"), list("PWA_STATIC_PREFIXES")...), staticPrefixes},
		"PWA_STATIC_PATHS":   {list("PWA_STATIC_PATHS"), keys(staticPaths)},
		"AUTH_RATE_LIMITED":  {list("AUTH_RATE_LIMITED_PATHS"), keys(authLimitedPaths)},
		"OAUTH_RATE_LIMITED": {list("OAUTH_RATE_LIMITED_PATHS"), keys(oauthLimitedPaths)},
		"PROTECTED_PREFIXES": {list("PROTECTED_PREFIXES"), protectedPrefixes},
		"CSRF_SAFE_METHODS":  {list("CSRF_SAFE_METHODS"), {"GET", "HEAD", "OPTIONS"}},
	} {
		node, golang := slices.Sorted(slices.Values(c[0])), slices.Sorted(slices.Values(c[1]))
		if len(node) == 0 || !slices.Equal(node, golang) {
			t.Errorf("%s 不同\nNode %q\nGo   %q", name, node, golang)
		}
	}
	matcher := `'/((?!` + strings.ReplaceAll(strings.ReplaceAll(strings.Join(unproxiedPrefixes, "|"), "/_next/", "_next/"), "|/", "|")[1:] + `).*)'`
	if !strings.Contains(string(b), strings.Replace(matcher, "favicon.ico", `favicon\\.ico`, 1)) {
		t.Errorf("matcher 不同：%s", matcher)
	}
}

func TestEntryLimitsOnlyEnabledAppleCapabilities(t *testing.T) {
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	encoded, err := x509.MarshalPKCS8PrivateKey(key)
	if err != nil {
		t.Fatal(err)
	}
	const appleNative = "/api/auth/apple"
	const appleWeb = "/api/auth/apple/start"
	const appleCallback = "/api/auth/apple/callback"
	const google = "/api/auth/google"

	for _, mode := range []string{"disabled", "native", "web", "both"} {
		t.Run(mode, func(t *testing.T) {
			env := map[string]string{
				"APPLE_TEAM_ID": "test-team", "APPLE_KEY_ID": "test-key",
				"APPLE_PRIVATE_KEY":          string(pem.EncodeToMemory(&pem.Block{Type: "PRIVATE KEY", Bytes: encoded})),
				"APPLE_GRANT_ENCRYPTION_KEY": strings.Repeat("ab", 32),
			}
			native, web := mode == "native" || mode == "both", mode == "web" || mode == "both"
			if native {
				env["APPLE_CLIENT_ID"] = "com.example.assetpilot"
			}
			if web {
				env["APPLE_WEB_CLIENT_ID"] = "com.example.assetpilot.web"
				env["APPLE_WEB_REDIRECT_URI"] = "https://a.example" + appleCallback
			}
			e := newEntry(t, env)
			for range 20 {
				for _, path := range []string{google, appleNative, appleWeb} {
					// 原生與 Web 在同時啟用時共用 Apple 額度。
					if mode == "both" && path == appleWeb {
						continue
					}
					if w := e.do("POST", path); w.Code != http.StatusOK {
						t.Fatalf("%s 提前擋下：%d %s", path, w.Code, w.Body)
					}
				}
			}
			for _, check := range []struct {
				path    string
				limited bool
			}{
				{google, true}, {appleNative, native}, {appleWeb, web}, {appleCallback, web},
				{"/api/auth/apple/state", native}, {"/api/account/link-apple", native},
				{"/api/account/link-apple/start", web},
			} {
				if w := e.do("POST", check.path, "Cookie", "authToken=x", "Origin", "https://a.example"); (w.Code == http.StatusTooManyRequests) != check.limited {
					t.Errorf("%s 限制應為 %t，得到 %d %s", check.path, check.limited, w.Code, w.Body)
				}
			}
		})
	}
}
