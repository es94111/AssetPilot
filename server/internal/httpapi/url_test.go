package httpapi

import (
	"net/http"
	"strings"
	"testing"
)

// 預期值取自 Next.js 16.5.3 正式模式的實際回應。
func TestCleanURLRedirects(t *testing.T) {
	e := newEntry(t, nil)
	for target, want := range map[string]string{
		"/api/health/": "/api/health", "/api/health/?x=1": "/api/health?x=1", "//api/health": "/api/health",
		"/api//health": "/api/health", "///api///health": "/api/health", `/api\health`: "/api/health",
		"/api/health//": "/api/health/", "/api/health/./": "/api/health", "/api/health/..": "/api",
		"/api/health/%2e": "/api/health", "/api/x/%2E%2e/": "/api", "/_next/": "/_next", "/icons/": "/icons",
		"/monitoring/": "/monitoring", "/dashboard/?": "/dashboard", "/dashboard/?a=%20+b&c": "/dashboard?a=%20%20b&c=",
		"//api/health?u=http://x//y": "/api/health?u=http://x//y", "/api/health/?u=a//b": "/api/health?u=a%2F%2Fb",
		"//evil.com": "/evil.com", `/\evil.com`: "/evil.com", "//evil.com/..": "/", `/\\evil.com/`: "/evil.com/",
		"/x//../evil.com//": "/evil.com/", "/%2f/": "/%2f", "/%2fevil.com/": "/%2fevil.com",
		"/a%20b/": "/a%20b", `/a"b/`: "/a%22b", "/a{b/": "/a%7Bb", "/a|b/": "/a|b", "/a^b/": "/a%5Eb", "/a`b/": "/a%60b",
		"/#//x": "/#/x", "/a/#b": "/a", `/a//?x="<>`: "/a/?x=%22%3C%3E", "/a/%2e%2e%2e/": "/a/%2e%2e%2e",
		"/settings/ledgers/?invite=abc": "/settings/ledgers?invite=abc",
	} {
		for _, method := range []string{"GET", "POST", "OPTIONS"} {
			w := e.do(method, target)
			h := w.Result().Header
			if w.Code != 308 || h.Get("Location") != want || h.Get("Refresh") != "0;url="+want || w.Body.String() != want {
				t.Errorf("%s %s 得到 %d %q，應轉到 %q", method, target, w.Code, h.Get("Location"), want)
			}
			if h.Get("X-Frame-Options") != "" || h["Content-Type"] != nil {
				t.Errorf("%s：Next.js 的 308 沒有安全標頭與 Content-Type，得到 %v", target, h)
			}
			if strings.HasPrefix(h.Get("Location"), "//") {
				t.Errorf("%s 會轉到外站", target)
			}
		}
	}
	if e.passed != 0 {
		t.Error("需要轉址的請求不應進到內層")
	}
}

func TestRedirectQueryIsNotCached(t *testing.T) {
	e := newEntry(t, nil)
	for _, target := range []string{"/settings/ledgers?invite=sample", "/settings/ledgers/?invite=sample", "//login?code=sample"} {
		w := e.do("GET", target)
		h := w.Result().Header
		if !strings.Contains(h.Get("Location"), "sample") || h.Get("Cache-Control") != "private, no-store" {
			t.Errorf("%s 的轉址應保留參數並禁止快取，得到 %v", target, h)
		}
	}
	if w := e.do("GET", "/icons/"); w.Code != 308 || w.Result().Header.Get("Cache-Control") != "" {
		t.Errorf("不帶參數的永久轉址應保留原有標頭，得到 %v", w.Header())
	}
}

func TestCleanURLNormalizes(t *testing.T) {
	e := newEntry(t, nil)
	for target, want := range map[string]string{
		"/api/health": "/api/health", "/api/./health": "/api/health", "/api/x/../health": "/api/health",
		"/api/x/%2e%2e/health": "/api/health", "/api/x/.%2E/health": "/api/health", "/../api/health": "/api/health",
		"/api/health#x": "/api/health", "/api/health?a=//": "/api/health", "/..": "/", "/a/..": "/", "/": "/",
		"/api/v1/..%2faccounts": "/api/v1/..%2faccounts", "/a/...": "/a/...",
		"/api/admin/line-expense-reminders/a%2fb": "/api/admin/line-expense-reminders/a%2fb",
	} {
		if w := e.do("GET", target); w.Code != 200 || w.Body.String() != "pass "+want {
			t.Errorf("%s 得到 %d %s，應為 %s", target, w.Code, w.Body, want)
		}
	}
	for _, target := range []string{"*", "http://evil.example/api/health", "/中", ""} {
		if w := e.do("GET", target); w.Code != 400 {
			t.Errorf("%q 得到 %d", target, w.Code)
		}
	}
}

// SEC-08：任何寫法都不能在沒登入時碰到受保護的路徑。
func TestEntryCannotBeBypassed(t *testing.T) {
	for _, target := range []string{
		"/_next/../api/accounts", "/_next/%2e%2e/api/accounts", "/icons/../api/accounts", "/icons/%2E%2e/api/accounts",
		"/monitoring/../api/accounts", "/monitoring/%2e%2e/api/accounts", "/_next/static/../../api/accounts",
		"/favicon.ico/../api/accounts", "/sw.js/../api/accounts", "/logo.x/../api/accounts",
		"/api/v1/../accounts", "/api/v1/%2e%2e/accounts", "/api/oauth/%2e%2e/accounts", "/api/setup/.%2e/accounts",
		"//api/accounts", "/api//accounts", `/\api/accounts`, "/api/accounts/", "/api/accounts#/../../login",
		"/login/../api/accounts", "/api/health/../accounts", "/api/accounts?/../../login",
		"/monitoring/../dashboard", "/_next/%2e%2e/dashboard", "/sw.js/../dashboard",
	} {
		e := newEntry(t, nil)
		w := e.do("GET", target)
		if e.passed != 0 || w.Code == http.StatusOK {
			t.Errorf("%s 繞過了入口檢查：%d %s", target, w.Code, w.Body)
		}
	}
}

// 入口檢查和路由要看到同一個路徑。編碼過的 .. 和 / 不能在中途被還原。
func TestPathIsNotReencoded(t *testing.T) {
	e := newEntry(t, nil)
	for target, want := range map[string]string{
		"/api/v1/..%2Faccounts/a|b": "/api/v1/..%2Faccounts/a%7Cb", "/x%2F..%2Fapi/a|b": "/x%2F..%2Fapi/a%7Cb",
		"/things/a%2Fb|c": "/things/a%2Fb%7Cc", "/things/a!$&'()*+,;=:@[]b": "/things/a!$&'()*+,;=:@[]b",
	} {
		if w := e.do("GET", target, "Cookie", "authToken=x"); w.Body.String() != "pass "+want {
			t.Errorf("%s 進到內層時是 %d %s", target, w.Code, w.Body)
		}
	}
}
