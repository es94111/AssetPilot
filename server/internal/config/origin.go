package config

import (
	"net/http"
	"net/netip"
	"net/url"
	"regexp"
	"strconv"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/textx"
)

// AppOrigin 對應 getConfiguredAppOrigin。APP_URL 沒有設定或不能當成信任來源時回傳空字串。
// 正式環境只接受 https，開發環境另外接受本機的 http。
func AppOrigin(env Env) string {
	u := parseWebURL(env.Get("APP_URL"))
	if u == nil {
		return ""
	}
	host := u.Hostname()
	local := !env.Production() && u.Scheme == "http" && (host == "localhost" || host == "127.0.0.1" || host == "::1")
	if u.Scheme != "https" && !local {
		return ""
	}
	if password, _ := u.User.Password(); u.User.Username() != "" || password != "" {
		return ""
	}
	if u.Path != "/" || u.RawQuery != "" || u.Fragment != "" {
		return ""
	}
	return u.Scheme + "://" + u.Host
}

var (
	webScheme     = regexp.MustCompile(`(?i)^(https?):[/\\]*`)
	forbiddenHost = regexp.MustCompile(`[\x00-\x20#/<>?@\\^|%\x7f-\x{10ffff}]`)
)

// parseWebURL 對應 new URL()，只處理 http 與 https，無法解析時回傳 nil。
// 主機名稱轉小寫，預設的連接埠會移除，和瀏覽器送來的 Origin 才比得起來。
//
// 主機名稱含中文等非 ASCII 字元時視為無法解析，請改填 xn-- 開頭的寫法。
func parseWebURL(raw string) *url.URL {
	raw = strings.NewReplacer("\t", "", "\n", "", "\r", "").Replace(textx.Trim(raw))
	m := webScheme.FindStringSubmatch(raw)
	if m == nil {
		return nil
	}
	rest := raw[len(m[0]):]
	// 查詢字串之前的反斜線等同斜線。
	if i := strings.IndexAny(rest, "?#"); i >= 0 {
		rest = strings.ReplaceAll(rest[:i], `\`, "/") + rest[i:]
	} else {
		rest = strings.ReplaceAll(rest, `\`, "/")
	}
	u, err := url.Parse(strings.ToLower(m[1]) + "://" + rest)
	if err != nil {
		return nil
	}
	host, port := strings.ToLower(u.Hostname()), u.Port()
	if strings.HasPrefix(u.Host, "[") {
		addr, err := netip.ParseAddr(host)
		if err != nil || !addr.Is6() || addr.Zone() != "" {
			return nil
		}
		host = "[" + addr.String() + "]"
	} else if host == "" || forbiddenHost.MatchString(host) {
		return nil
	}
	u.Host = host
	if port != "" {
		n, err := strconv.ParseUint(port, 10, 16)
		if err != nil {
			return nil
		}
		if (u.Scheme == "https" && n != 443) || (u.Scheme == "http" && n != 80) {
			u.Host += ":" + strconv.FormatUint(n, 10)
		}
	}
	// URL 會先化簡 /. 與 /x/..，連續斜線則保留。
	if u = u.ResolveReference(u); u.Path == "" {
		u.Path = "/"
	}
	return u
}

func allowedOrigins(env Env) []string {
	var out []string
	for origin := range strings.SplitSeq(env.Get("ALLOWED_ORIGINS"), ",") {
		if origin = textx.Trim(origin); origin != "" {
			out = append(out, origin)
		}
	}
	if single := AppOrigin(env); len(out) == 0 && single != "" {
		out = []string{single}
	}
	return out
}

// PasskeyOrigin 對應 resolvePasskeyExpectedOrigin，回傳 Passkey 驗證時預期的來源。
//
// origin 是空字串代表沒有可信任的來源，必須拒絕。只有非正式環境且沒有任何設定時
// 才採用請求自帶的來源，此時 fellBack 為 true。
func PasskeyOrigin(env Env, requestOrigin string) (origin string, fellBack bool) {
	if allowed := allowedOrigins(env); len(allowed) > 0 {
		request := textx.Trim(requestOrigin)
		for _, candidate := range allowed {
			if request == candidate {
				return candidate, false
			}
		}
		return allowed[0], false
	}
	if !env.Production() && requestOrigin != "" {
		return requestOrigin, true
	}
	return "", false
}

// TrustedBrowserOrigin 對應 isTrustedBrowserOrigin，用在會簽發工作階段的瀏覽器端點。
// Origin 標頭必須存在，且完全符合信任清單。
func TrustedBrowserOrigin(env Env, h http.Header) bool {
	// 重複的標頭照 Node 以逗號相連，不能只看第一個。
	origin := textx.Trim(strings.Join(h.Values("Origin"), ", "))
	if origin == "" {
		return false
	}
	expected, _ := PasskeyOrigin(env, origin)
	return expected == origin
}

// SignInOrigin 用在會送出登入 Cookie 的端點。有 Origin 就必須在信任清單內，沙箱頁面送的 null 不通過。
//
// 攻擊者可以準備好自己帳號的登入內容，做成表單讓別人的瀏覽器送出，那個人之後記的帳就會進攻擊者的帳號。
// 瀏覽器送出表單一定會帶 Origin，沒有 Origin 的不是瀏覽器，所以放行。
func SignInOrigin(env Env, h http.Header) bool {
	return textx.Trim(strings.Join(h.Values("Origin"), ", ")) == "" || TrustedBrowserOrigin(env, h)
}

// WebOrigin 是網址的來源，例如 https://asset.example.com。不是 http 或 https 網址時回傳空字串。
func WebOrigin(raw string) string {
	if u := parseWebURL(raw); u != nil {
		return u.Scheme + "://" + u.Host
	}
	return ""
}

// WebLogin 是登入頁需要的公開設定，沒有設定的項目為 null。
type WebLogin struct {
	GoogleClientID   *string `json:"googleClientId"`
	GoogleCodeFlow   bool    `json:"googleCodeFlow"`
	TurnstileSiteKey *string `json:"turnstileSiteKey"`
}

// WebLoginConfig 對應 getWebLoginConfig，不會帶出任何密鑰。
func WebLoginConfig(env Env) WebLogin {
	optional := func(name string) *string {
		if v := env.Get(name); v != "" {
			return &v
		}
		return nil
	}
	google := optional("GOOGLE_CLIENT_ID")
	return WebLogin{
		GoogleClientID:   google,
		GoogleCodeFlow:   google != nil && env.Get("GOOGLE_CLIENT_SECRET") != "",
		TurnstileSiteKey: optional("CLOUDFLARE_TURNSTILE_SITE_KEY"),
	}
}
