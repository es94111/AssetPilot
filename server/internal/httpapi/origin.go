package httpapi

import (
	"cmp"
	"net/http"
	"net/url"
	"regexp"
	"slices"
	"strings"
	"unicode/utf8"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

// CookieValue 對應 request.cookies.get(name)?.value，沒有時回傳空字串。
//
// 不用標準庫的 r.Cookie：它遇到引號或特殊字元會略過整個 Cookie，同名時取第一個，
// Next.js 則取最後一個。兩邊認定的登入狀態不同，就可能繞過 CSRF 檢查。
// 內容會先做網址解碼，解不開的略過。
func CookieValue(h http.Header, name string) string {
	value := ""
	for pair := range strings.SplitSeq(textx.FromLatin1(strings.Join(h.Values("Cookie"), "; ")), ";") {
		key, raw, found := strings.Cut(strings.TrimLeft(pair, " "), "=")
		if key != name {
			continue
		}
		if !found {
			raw = "true"
		}
		if decoded, err := url.PathUnescape(raw); err == nil && utf8.ValidString(decoded) {
			value = decoded
		}
	}
	return value
}

// OriginRules 擋下從其他網站冒用登入狀態送來的請求（CSRF 防護），對應 proxy.ts 與
// lib/apiHelpers.ts 的 isOriginAllowed。入口和登入檢查用同一份規則。
type OriginRules struct {
	allowed []string // ALLOWED_ORIGINS
	self    string   // 伺服器自己的監聽位址，對應 request.nextUrl.origin
}

var loopbackHost = regexp.MustCompile(`^(127(\.\d{1,3}){3}|\[::1\]|localhost)$`)

func NewOriginRules(env config.Env) OriginRules {
	var rules OriginRules
	for s := range strings.SplitSeq(env.Get("ALLOWED_ORIGINS"), ",") {
		if s = jsin.Trim(s); s != "" {
			rules.allowed = append(rules.allowed, s)
		}
	}
	host, port := env.Get("HOSTNAME"), env.Get("PORT")
	if strings.Contains(host, ":") && !strings.HasPrefix(host, "[") {
		host = "[" + host + "]"
	}
	if host == "" || loopbackHost.MatchString(host) {
		host = "localhost" // NextURL 會把所有本機位址都寫成 localhost
	}
	if port == "" {
		port = "3000"
	}
	rules.self = host + ":" + port
	return rules
}

// Blocks 回答帶著登入 Cookie 的請求是否要以「請求來源不被允許」擋下。
//
// 只讀的方法不檢查。帶 Bearer 標頭的也不檢查，瀏覽器的跨站請求無法自行加上這個標頭。
func (o OriginRules) Blocks(r *http.Request) bool {
	switch strings.ToUpper(r.Method) {
	case http.MethodGet, http.MethodHead, http.MethodOptions:
		return false
	}
	return !strings.HasPrefix(Header(r.Header, "Authorization"), "Bearer ") && !o.allows(r)
}

func (o OriginRules) allows(r *http.Request) bool {
	origin := Header(r.Header, "Origin")
	if origin == "" {
		origin = Header(r.Header, "Referer")
	} else if _, host, ok := strings.Cut(origin, "://"); !ok || strings.ContainsAny(strings.TrimSuffix(host, "/"), "/@?#,") {
		// 只有 Referer 可以帶路徑和參數。先排除多個來源，避免正規化時丟掉第二個值。
		return false
	}
	normalized, ok := normalizeOrigin(origin)
	if !ok {
		return false
	}
	if len(o.allowed) > 0 {
		return slices.Contains(o.allowed, normalized) || slices.Contains(o.allowed, origin)
	}
	// Next.js 會先補上 X-Forwarded-Proto，所以沒有這個標頭時一律是 http。
	forwarded := Header(r.Header, "X-Forwarded-Proto")
	selfScheme := "http"
	if strings.Contains(forwarded, "https") {
		selfScheme = "https"
	}
	if self, ok := normalizeOrigin(selfScheme + "://" + o.self); ok && normalized == self {
		return true
	}
	host := cmp.Or(Header(r.Header, "X-Forwarded-Host"), r.Host)
	return host != "" && normalized == cmp.Or(forwarded, "http")+"://"+host
}

// normalizeOrigin 對應 new URL(value) 的 protocol 加 host：轉小寫並拿掉預設的連接埠。
// 只接受 http 與 https，看不懂的一律視為不可信任。
func normalizeOrigin(value string) (string, bool) {
	u, err := url.Parse(jsin.Trim(value))
	if err != nil || u.Hostname() == "" {
		return "", false
	}
	host := strings.ToLower(u.Host)
	switch u.Scheme {
	case "http":
		host = strings.TrimSuffix(host, ":80")
	case "https":
		host = strings.TrimSuffix(host, ":443")
	default:
		return "", false
	}
	return u.Scheme + "://" + strings.TrimSuffix(host, ":"), true
}
