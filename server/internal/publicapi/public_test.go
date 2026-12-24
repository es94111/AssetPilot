package publicapi

import (
	"encoding/json"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// people 是登入檢查的替身：Cookie 的值就是身分，admin 才是管理員。
type people struct{ access.Ledgers }

func (people) Authenticate(r *http.Request) (auth.Identity, error) {
	id := httpapi.CookieValue(r.Header, "authToken")
	if id == "expired" {
		return auth.Identity{}, httpapi.Reject(401, "登入已失效")
	}
	return auth.Identity{OwnerID: id, ActorID: id}, nil
}

func (people) CheckAdmin(_ *http.Request, id auth.Identity, _ bool) error {
	if id.ActorID != "admin" {
		return httpapi.Reject(403, "需要管理員權限")
	}
	return nil
}
func (people) IsDataPath(string) bool { return false }

// offline 擋下所有對外連線。
type offline struct{}

func (offline) RoundTrip(*http.Request) (*http.Response, error) { return nil, io.ErrUnexpectedEOF }

func deps(env map[string]string, s *store.Store) *core.Deps {
	d := &core.Deps{
		Env: config.FromMap(env), Store: s, Log: slog.New(slog.DiscardHandler),
		Now:    func() time.Time { return time.Date(2026, 12, 23, 6, 7, 18, 0, time.UTC) },
		HTTP:   &http.Client{Transport: offline{}},
		Access: &access.Guard{Auth: people{}, Ledgers: people{}},
	}
	d.ClientIP = httpapi.ClientIPFunc(d.Env)
	d.Auth = auth.New(auth.Options{Store: s, Env: d.Env, Now: d.Now, Log: d.Log, HTTP: d.HTTP})
	return d
}

// site 是完整的請求路徑：入口、Router 與這個套件的 22 個檔案。
func site(d *core.Deps) http.Handler {
	rt := httpapi.NewRouter("public,retired", http.NotFoundHandler())
	rt.Log, rt.Final = d.Log, true
	RegisterPublic(rt, d)
	RegisterRetired(rt, d)
	return httpapi.Entry(httpapi.EntryOptions{Env: d.Env, Now: d.Now, Log: d.Log})(rt)
}

func do(h http.Handler, method, target, cookie, body string) *httptest.ResponseRecorder {
	r := httptest.NewRequest(method, target, strings.NewReader(body))
	if cookie != "" {
		r.Header.Set("Cookie", "authToken="+cookie)
		r.Header.Set("Origin", "http://example.com")
	}
	w := httptest.NewRecorder()
	h.ServeHTTP(w, r)
	return w
}

const (
	lineGone     = `{"error":"LINE 整合已停止提供","code":"line_integration_retired"}`
	appleGone    = `{"error":"Apple 登入已停止提供，請改用 Google 或 Passkey","code":"apple_login_retired"}`
	passwordGone = `{"error":"目前僅支援透過 Google 或 Passkey 登入／註冊","code":"password_auth_disabled"}`
)

// 每個路徑對每種方法的狀態碼、Allow 與本文都取自 Next.js 16.5.3 的實際回應。
func TestMethodsMatchNext(t *testing.T) {
	d := deps(nil, testdb.New(t))
	for _, c := range []struct{ path, cookie, allow, body, cache string }{
		{"/api/health", "", "GET, HEAD, OPTIONS", `{"status":"ok"}`, "no-store"},
		{"/api/config", "", "GET, HEAD, OPTIONS", "", ""},
		{"/api/sentry-config", "", "GET, HEAD, OPTIONS", `{"dsn":null,"environment":"production","tracesSampleRate":0.1}`, "no-store"},
		{"/api/external-apis", "u", "GET, HEAD, OPTIONS", "", "public, max-age=3600"},
		{"/api/changelog", "u", "GET, HEAD, OPTIONS", "", "no-store, no-cache, must-revalidate, proxy-revalidate"},
		{"/api/i18n/locale", "", "OPTIONS, POST", `{"error":"不支援的語言"}`, ""},
		{"/api/system/update-app", "admin", "OPTIONS, POST", `{"error":"系統更新功能在 Next.js 執行環境中不支援，請使用 Docker 或 PM2 管理服務更新"}`, ""},
		{"/monitoring", "", "OPTIONS, POST", "Not found", ""},
		{"/api/auth/login", "", "OPTIONS, POST", passwordGone, ""},
		{"/api/auth/register", "", "OPTIONS, POST", passwordGone, ""},
		{"/api/account/link-line", "", "OPTIONS, POST", lineGone, "no-store"},
		{"/api/account/settings/line", "", "DELETE, OPTIONS", lineGone, "no-store"},
		{"/api/admin/line-expense-reminders", "", "GET, HEAD, OPTIONS, POST", lineGone, "no-store"},
		{"/api/admin/line-expense-reminders/a%2fb", "", "DELETE, OPTIONS, PUT", lineGone, "no-store"},
		{"/api/admin/line-expense-reminders/abc/run-now", "", "OPTIONS, POST", lineGone, "no-store"},
		{"/api/auth/line", "", "OPTIONS, POST", lineGone, "no-store"},
		{"/api/auth/line/authorize", "", "GET, HEAD, OPTIONS", lineGone, "no-store"},
		{"/api/auth/line/state", "", "GET, HEAD, OPTIONS", lineGone, "no-store"},
		{"/api/line/webhook", "", "OPTIONS, POST", lineGone, "no-store"},
		{"/api/auth/apple", "", "OPTIONS, POST", appleGone, "no-store"},
		{"/api/auth/apple/state", "", "GET, HEAD, OPTIONS", appleGone, "no-store"},
		{"/api/account/link-apple", "", "OPTIONS, POST", appleGone, "no-store"},
	} {
		h := site(d) // 每個路徑重新計算額度
		allowed := strings.Split(c.allow, ", ")
		for _, method := range []string{"GET", "HEAD", "POST", "PUT", "PATCH", "DELETE", "OPTIONS", "PROPFIND"} {
			w := do(h, method, c.path, c.cookie, "{}")
			if w.Header().Get("X-Frame-Options") != "SAMEORIGIN" {
				t.Errorf("%s %s 沒有安全標頭", method, c.path)
			}
			switch {
			case method == "OPTIONS":
				if w.Code != 204 || w.Header().Get("Allow") != c.allow || w.Body.Len() > 0 {
					t.Errorf("OPTIONS %s 得到 %d Allow=%q", c.path, w.Code, w.Header().Get("Allow"))
				}
			case method == "PROPFIND":
				if w.Code != 400 {
					t.Errorf("PROPFIND %s 得到 %d", c.path, w.Code)
				}
			case !slices.Contains(allowed, method):
				if w.Code != 405 || w.Header().Get("Allow") != "" || w.Body.Len() > 0 {
					t.Errorf("%s %s 得到 %d %s", method, c.path, w.Code, w.Body)
				}
			default:
				if w.Code == 405 || w.Code >= 500 && w.Code != 501 || w.Header().Get("Cache-Control") != c.cache {
					t.Errorf("%s %s 得到 %d Cache-Control=%q", method, c.path, w.Code, w.Header().Get("Cache-Control"))
				}
				if (c.body == lineGone || c.body == appleGone || c.body == passwordGone) && w.Code != 410 {
					t.Errorf("%s %s 得到 %d，應為 410", method, c.path, w.Code)
				}
				if c.body != "" && w.Body.String() != c.body {
					t.Errorf("%s %s 得到 %s", method, c.path, w.Body)
				}
			}
		}
	}
}

func TestRegisteredOperations(t *testing.T) {
	rt := httpapi.NewRouter("public,retired", http.NotFoundHandler())
	RegisterPublic(rt, &core.Deps{})
	RegisterRetired(rt, &core.Deps{})
	if got := len(rt.Owned()); got != 24 {
		t.Errorf("登記了 %d 個操作，22 個路由檔案共應有 24 個", got)
	}
}

func TestLoginRequiredEndpoints(t *testing.T) {
	h := site(deps(nil, nil))
	for _, c := range []struct {
		method, path, cookie string
		status               int
		body                 string
	}{
		{"GET", "/api/changelog", "", 401, `{"error":"請先登入"}`},
		{"GET", "/api/changelog", "expired", 401, `{"error":"登入已失效"}`},
		{"POST", "/api/system/update-app", "", 401, `{"error":"請先登入"}`},
		{"POST", "/api/system/update-app", "u", 403, `{"error":"需要管理員權限"}`},
		{"GET", "/api/external-apis", "", 401, `{"error":"請先登入"}`},
		{"GET", "/api/external-apis", "expired", 200, ""}, // Node 沒有檢查登入是否有效
	} {
		w := do(h, c.method, c.path, c.cookie, "")
		if w.Code != c.status || (c.body != "" && w.Body.String() != c.body) {
			t.Errorf("%+v 得到 %d %s", c, w.Code, w.Body)
		}
	}
}

func TestExternalAPIsMatchNode(t *testing.T) {
	node, err := os.ReadFile(filepath.Join("..", "..", "..", "lib", "external-apis.json"))
	if err != nil {
		t.Fatal(err)
	}
	var want []map[string]any
	var copied []map[string]any
	if json.Unmarshal(node, &want) != nil || json.Unmarshal(externalAPIList, &copied) != nil {
		t.Fatal("JSON 格式錯誤")
	}
	for _, api := range want {
		delete(api, "category")
	}
	var got struct {
		APIs []map[string]any `json:"apis"`
	}
	w := do(site(deps(nil, nil)), "GET", "/api/external-apis", "u", "")
	if err := json.Unmarshal(w.Body.Bytes(), &got); err != nil {
		t.Fatal(err)
	}
	a, _ := json.Marshal(want)
	b, _ := json.Marshal(got.APIs)
	if string(a) != string(b) || len(want) == 0 {
		t.Errorf("清單和 lib/external-apis.json 不同，請重新複製到 internal/publicapi/\nNode %s\nGo   %s", a, b)
	}
}

func TestLocale(t *testing.T) {
	h := site(deps(nil, nil))
	const unsupported, invalid = `{"error":"不支援的語言"}`, `{"error":"無效的請求內容"}`
	for body, want := range map[string]string{
		`{"locale":"en"}`: "", `{"locale":"zh-TW"}`: "", "\uFEFF" + `{"locale":"pt-BR"}`: "", `{"locale":"xx","locale":"en"}`: "",
		`{"locale":"xx"}`: unsupported, `{"locale":"EN"}`: unsupported, `{"locale":1}`: unsupported, `{}`: unsupported,
		`null`: unsupported, `[]`: unsupported, `1`: unsupported, `"zh-TW"`: unsupported, `{"Locale":"en"}`: unsupported,
		``: invalid, `{bad`: invalid, `{"locale":"en"} x`: invalid,
	} {
		w := do(h, "POST", "/api/i18n/locale", "", body)
		cookie := w.Header().Get("Set-Cookie")
		if want == "" {
			const expected = "locale=zh-TW; Path=/; Expires=Thu, 23 Dec 2027 06:07:18 GMT; Max-Age=31536000; SameSite=Lax"
			if w.Code != 200 || w.Body.String() != `{"ok":true,"locale":"zh-TW"}` || cookie != expected {
				t.Errorf("%s 得到 %d %s %s", body, w.Code, w.Body, cookie)
			}
		} else if w.Code != 400 || w.Body.String() != want || cookie != "" {
			t.Errorf("%q 得到 %d %s，應為 %s", body, w.Code, w.Body, want)
		}
	}
}
