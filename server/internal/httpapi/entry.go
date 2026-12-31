package httpapi

import (
	"log/slog"
	"net/http"
	"net/url"
	"regexp"
	"slices"
	"strings"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
)

// 以下清單對應 proxy.ts 的同名常數，改動時兩邊要一起改。
var (
	publicPaths = set(
		"/login", "/login/recovery", "/setup", "/mcp", "/privacy", "/terms",
		"/api/auth/login", "/api/auth/logout", "/api/auth/register",
		"/api/auth/google", "/api/auth/google/state", "/api/app/auth-ticket/exchange",
		"/api/app/integrity/nonce",
		"/api/config", "/api/sentry-config",
		"/api/auth/apple", "/api/auth/apple/state", "/api/auth/apple/start", "/api/auth/apple/callback", "/api/account/link-apple",
		// 已退役，不必登入就回 410。
		"/api/auth/line", "/api/auth/line/authorize", "/api/auth/line/state",
		"/api/line/webhook", "/api/account/link-line", "/api/account/settings/line",
		"/api/admin/line-expense-reminders",
		"/api/health", "/api/i18n/locale", "/api/mcp", "/offline",
		// 由路由自己檢查 Bearer 憑證。
		"/api/app/notification-capture/parse",
		"/api/ledgers/invitations/preview", // 登入前就要用，由路由決定給多少
	)
	publicPrefixes = []string{
		"/api/auth/passkey/", "/api/auth/recovery/", "/api/setup/", "/api/oauth/",
		"/api/admin/line-expense-reminders/",
		"/api/v1/", // 由路由自己檢查 API Token
	}
	staticPaths    = set("/sw.js", "/manifest.webmanifest")
	staticPrefixes = []string{"/_next/", "/favicon.", "/logo.", "/icons/"}
	// unproxiedPrefixes 對應 config.matcher，這些路徑完全不經過 proxy.ts。
	unproxiedPrefixes = []string{"/monitoring", "/_next/static", "/_next/image", "/favicon.ico"}
	protectedPrefixes = []string{
		"/dashboard", "/accounts", "/transactions", "/categories", "/budgets",
		"/reports", "/stocks", "/settings", "/admin", "/api/",
	}

	authLimitedPaths = set(
		"/api/auth/recovery/verify", "/api/auth/recovery/complete",
		"/api/setup/passkey/challenge", "/api/setup/passkey/register",
		"/api/auth/login", "/api/auth/register", "/api/auth/google",
		"/api/auth/passkey/challenge", "/api/auth/passkey/login",
	)
	oauthLimitedPaths = set("/api/oauth/authorize", "/api/oauth/token", "/api/oauth/revoke")
	authorizePage     = set("/oauth/authorize")
	registerPath      = set("/api/oauth/register")
	invitePreview     = set("/api/ledgers/invitations/preview")
)

func set(values ...string) map[string]bool {
	m := make(map[string]bool, len(values))
	for _, v := range values {
		m[v] = true
	}
	return m
}

func hasAnyPrefix(path string, prefixes []string) bool {
	return slices.ContainsFunc(prefixes, func(p string) bool { return strings.HasPrefix(path, p) })
}

// unproxied 回答這個路徑是否不受 proxy.ts 與它的本文大小限制。
func unproxied(path string) bool { return hasAnyPrefix(path, unproxiedPrefixes) }

// EntryOptions 是入口檢查需要的相依物件。Now 必填，用 core.Deps.Now。
type EntryOptions struct {
	Env      config.Env
	Now      func() time.Time
	Log      *slog.Logger
	ClientIP func(*http.Request) string // 見 ClientIPFunc
}

// Entry 是所有請求的入口，包在 Router 外層，對應 proxy.ts 與 next.config.ts。
//
// 由外到內：存取紀錄與異常攔截 → 整理網址 → 安全標頭 → 限流、CSRF、有沒有 Cookie。
// 只檢查 Cookie 存不存在，內容是否有效由 access.Guard 負責。
func Entry(o EntryOptions) func(http.Handler) http.Handler {
	if o.Log == nil {
		o.Log = slog.Default()
	}
	if o.ClientIP == nil {
		o.ClientIP = ClientIPFunc(o.Env)
	}
	return func(next http.Handler) http.Handler {
		return accessLog(o.Log, o.Now, cleanURL(configHeaders(o.Env, newGate(o, next))))
	}
}

// pathLimit 是一組共用額度的路徑，超過時回 429。
type pathLimit struct {
	applies func(path string) bool
	limiter *Limiter
	body    string
}

const tooMany = `{"error":"請求過於頻繁，請稍後再試"}`

// isPublic 是不必登入，或由路由自己檢查憑證的路徑。
func isPublic(path string) bool { return publicPaths[path] || hasAnyPrefix(path, publicPrefixes) }

// isCostly 是每一次都要用到外部服務的：收據辨識可能要付費，邀請、測試信與立即寄送會寄到別人的信箱。
func isCostly(path string) bool {
	return path == "/api/transactions/receipt-ocr" || path == "/api/admin/test-email" || strings.HasSuffix(path, "/run-now") ||
		strings.HasPrefix(path, "/api/ledgers/") && strings.HasSuffix(path, "/members")
}

type gate struct {
	limits   []pathLimit
	origins  OriginRules
	clientIP func(*http.Request) string
	next     http.Handler
}

func newGate(o EntryOptions, next http.Handler) *gate {
	const quarter = 15 * time.Minute
	limit := func(applies func(string) bool, max int, window time.Duration, body string) pathLimit {
		l := NewLimiter(max, window)
		l.now = o.Now
		return pathLimit{applies, l, body}
	}
	in := func(paths map[string]bool) func(string) bool { return func(p string) bool { return paths[p] } }
	apple := config.AppleLogin(o.Env)
	appleNative, appleWeb := apple.NativeEnabled(), apple.WebEnabled()
	appleAuth := func(path string) bool {
		switch path {
		case "/api/auth/apple", "/api/auth/apple/state", "/api/account/link-apple":
			return appleNative
		case "/api/auth/apple/start", "/api/auth/apple/callback", "/api/account/link-apple/start":
			return appleWeb
		default:
			return false
		}
	}
	const loginLimit = `{"error":"登入嘗試次數過多，請 15 分鐘後再試"}`
	// 公開 API 在驗證憑證以前就有自己的額度（APIRules），比這裡細。
	open := func(p string) bool {
		return strings.HasPrefix(p, "/api/") && !strings.HasPrefix(p, "/api/v1/") && isPublic(p)
	}
	return &gate{
		origins: NewOriginRules(o.Env), clientIP: o.ClientIP, next: next,
		// 順序與 proxy.ts 相同：被前一項擋下的請求不會消耗後面的額度。
		limits: []pathLimit{
			limit(in(authLimitedPaths), 20, quarter, loginLimit),
			limit(appleAuth, 20, quarter, loginLimit),
			limit(in(oauthLimitedPaths), 100, quarter, `{"error":"too_many_requests","error_description":"OAuth 請求過於頻繁，請稍後再試"}`),
			limit(in(authorizePage), 30, quarter, `{"error":"too_many_requests","error_description":"OAuth 授權請求過於頻繁，請稍後再試"}`),
			limit(in(registerPath), 20, time.Hour, `{"error":"too_many_requests","error_description":"MCP client 註冊請求過於頻繁，請稍後再試"}`),
			limit(in(invitePreview), 30, quarter, tooMany), // 打開一次連結只要一次，擋的是拿整批舊連結來查
			limit(open, 600, quarter, tooMany),
			limit(isCostly, 600, quarter, tooMany),
			// 要登入的 API 比 proxy.ts 寬。新的畫面換一頁要讀五、六次，一家人共用一個 IP 時 600 次不夠用。
			limit(under("/api/"), 3000, quarter, tooMany),
		},
	}
}

func (g *gate) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	path := r.URL.EscapedPath()
	if unproxied(path) || staticPaths[path] || hasAnyPrefix(path, staticPrefixes) {
		g.next.ServeHTTP(w, r)
		return
	}
	ip := g.clientIP(r)
	for _, l := range g.limits {
		if l.applies(path) && !l.limiter.Allow(ip) {
			reject(w, r, failure(http.StatusTooManyRequests, l.body))
			return
		}
	}
	api := strings.HasPrefix(path, "/api/")
	public := isPublic(path)
	signedIn := CookieValue(r.Header, "authToken") != ""
	if api && !public && signedIn && g.origins.Blocks(r) {
		reject(w, r, failure(http.StatusForbidden, `{"error":"請求來源不被允許（CSRF 防護）"}`))
		return
	}
	switch {
	case public || signedIn || !hasAnyPrefix(path, protectedPrefixes):
		g.next.ServeHTTP(w, r)
	case api:
		reject(w, r, failure(http.StatusUnauthorized, `{"error":"請先登入"}`))
	default:
		reject(w, r, redirect(http.StatusTemporaryRedirect, loginURL(path, r.URL.RawQuery)))
	}
}

const ledgersPage = "/settings/ledgers"

// 這三頁有要再登入一次才能做的設定，登入以後要回得去，和 lib/loginReturn.ts 的清單相同。
// 用 Apple 登入回來時瀏覽器不帶 Cookie，會先被轉到登入頁，所以轉址時就要記住是哪一頁。
const (
	AdminPage    = "/settings/admin"
	AccountPage  = "/settings/account"
	TransferPage = "/settings/export"
)

var appleError = regexp.MustCompile(`^[a-z_]{1,40}$`)

// SettingsReturn 是登入後要回到的設定頁，只帶那一頁認得的參數，不把網址裡的其他東西帶到登入頁。
// 不是這三頁時回傳空字串。
func SettingsReturn(page string, query url.Values) string {
	keep := url.Values{}
	switch page {
	case AdminPage:
		switch tab := query.Get("tab"); tab { // 分區見 components/features/admin/sections.ts
		case "users", "signup", "logins", "email", "push", "reports", "stocks", "ai", "backup", "photos", "audit", "keys", "certs", "time":
			keep.Set("tab", tab)
		}
	case AccountPage: // 見 AccountSettingsClient.tsx
		if query.Get("open") == "security" {
			keep.Set("open", "security")
		}
		if query.Get("appleLinked") == "1" {
			keep.Set("appleLinked", "1")
		}
		if reason := query.Get("appleError"); appleError.MatchString(reason) {
			keep.Set("appleError", reason)
		}
	case TransferPage:
	default:
		return ""
	}
	if len(keep) > 0 {
		page += "?" + keep.Encode()
	}
	return page
}

// loginURL 保留帳本邀請和上面那三頁。站內切換頁面抓的是 .txt 與 __next.*.txt。
func loginURL(path, rawQuery string) string {
	page, _, _ := strings.Cut(path, "/__next.")
	path = strings.TrimSuffix(page, ".txt")
	query, _ := url.ParseQuery(rawQuery)
	if back := SettingsReturn(path, query); back != "" {
		return "/login?returnTo=" + formEscape(back)
	}
	if path != ledgersPage {
		return "/login"
	}
	q := parseQuery(rawQuery)
	// _rsc 是 Next.js 站內切換頁面時自己加的參數。
	q.names = slices.DeleteFunc(q.names, func(name string) bool { return name == "_rsc" })
	if search := q.encode(formEscape); search != "" {
		path += "?" + search
	}
	return "/login?returnTo=" + formEscape(path)
}
