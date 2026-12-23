package httpapi

import (
	"net/http"
	"net/url"
	"regexp"
	"slices"
	"strings"
	"unicode/utf8"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/jsin"
)

// CookieValue 對應 request.cookies.get(name)?.value，沒有時回傳空字串。
//
// 不用標準庫的 r.Cookie：它遇到引號或特殊字元會略過整個 Cookie，同名時取第一個，
// Next.js 則取最後一個。兩邊認定的登入狀態不同，就可能繞過 CSRF 檢查。
func CookieValue(h http.Header, name string) string {
	value := ""
	for pair := range strings.SplitSeq(strings.Join(h.Values("Cookie"), "; "), ";") {
		key, raw, found := strings.Cut(strings.TrimLeft(pair, " "), "=")
		if key != name {
			continue
		}
		if !found {
			raw = "true"
		}
		decoded, err := url.PathUnescape(raw)
		if err == nil && (decoded == raw || utf8.ValidString(decoded)) {
			value = decoded
		}
	}
	return value
}

// originRules 對應 proxy.ts 的 isOriginAllowed。
type originRules struct {
	allowed []string // ALLOWED_ORIGINS
	self    string   // 伺服器自己的監聽位址，對應 request.nextUrl.origin
}

var loopbackHost = regexp.MustCompile(`^(127(\.\d{1,3}){3}|\[::1\]|localhost)$`)

func newOriginRules(env config.Env) originRules {
	var rules originRules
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

func (o originRules) allows(r *http.Request) bool {
	origin := strings.Join(r.Header.Values("Origin"), ", ")
	if origin == "" {
		origin = r.Header.Get("Referer")
	}
	normalized, ok := normalizeOrigin(origin)
	if !ok {
		return false
	}
	if len(o.allowed) > 0 {
		return slices.Contains(o.allowed, normalized) || slices.Contains(o.allowed, origin)
	}
	// Next.js 會先補上 X-Forwarded-Proto，所以沒有這個標頭時一律是 http。
	forwarded := strings.Join(r.Header.Values("X-Forwarded-Proto"), ", ")
	selfScheme := "http"
	if strings.Contains(forwarded, "https") {
		selfScheme = "https"
	}
	if self, ok := normalizeOrigin(selfScheme + "://" + o.self); ok && normalized == self {
		return true
	}
	host := strings.Join(r.Header.Values("X-Forwarded-Host"), ", ")
	if host == "" {
		host = r.Host
	}
	if forwarded == "" {
		forwarded = "http"
	}
	return host != "" && normalized == forwarded+"://"+host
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
