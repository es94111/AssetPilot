package auth

import (
	"net/http"
	"net/url"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/es94111/AssetPilot/server/internal/httpapi"
)

// CookieName 是登入 Cookie 的名稱。
const CookieName = "authToken"

// CookieToken 對應 request.cookies.get("authToken")?.value，沒有時是空字串。
//
// 不用 r.Cookie：同名 Cookie 有好幾個時，Next.js 取最後一個，標準庫取第一個。
// 內容會先做網址解碼，解不開的略過。
func CookieToken(r *http.Request) string {
	token := ""
	for i, pair := range strings.Split(strings.Join(r.Header["Cookie"], "; "), ";") {
		if i > 0 {
			pair = strings.TrimLeft(pair, " ")
		}
		name, value, hasValue := strings.Cut(pair, "=")
		if name != CookieName {
			continue
		}
		if !hasValue {
			value = "true"
		}
		if v, err := url.PathUnescape(value); err == nil && utf8.ValidString(v) {
			token = v
		}
	}
	return token
}

// SetCookie 對應 setAuthCookie，效期跟著憑證實際的到期時間。
func (s *Service) SetCookie(resp *httpapi.Response, token string) {
	now := s.nowMS()
	seconds := int64(7 * 24 * 60 * 60)
	if exp := tokenExpiresAt(token); exp > now {
		seconds = (exp - now + 500) / 1000
	}
	c := &http.Cookie{
		Name: CookieName, Value: token, Path: "/",
		HttpOnly: true, Secure: s.Env.Production(), SameSite: http.SameSiteStrictMode,
	}
	if seconds > 0 {
		c.MaxAge = int(seconds)
		c.Expires = time.UnixMilli(now + seconds*1000)
	} else {
		c.MaxAge = -1 // 標準庫用負數表示 Max-Age=0
	}
	resp.Cookies = append(resp.Cookies, c)
}

// ClearCookie 對應 clearAuthCookie。Next.js 的 cookies.delete 只送 Path 和過去的 Expires，沒有其他屬性。
func ClearCookie(resp *httpapi.Response) {
	resp.Cookies = append(resp.Cookies, &http.Cookie{Name: CookieName, Path: "/", Expires: time.Unix(0, 0)})
}
