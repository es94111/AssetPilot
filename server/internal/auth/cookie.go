package auth

import (
	"net/http"
	"time"

	"github.com/es94111/AssetPilot/server/internal/httpapi"
)

// CookieName 是登入 Cookie 的名稱。
const CookieName = "authToken"

// CookieToken 對應 request.cookies.get("authToken")?.value，沒有時是空字串。
func CookieToken(r *http.Request) string { return httpapi.CookieValue(r.Header, CookieName) }

// SetCookie 對應 setAuthCookie，效期跟著憑證實際的到期時間。
func (s *Service) SetCookie(resp *httpapi.Response, token string) {
	now := s.nowMS()
	seconds := int64(7 * 24 * 60 * 60)
	if exp := tokenExpiresAt(token); exp > now {
		seconds = (exp - now + 500) / 1000
	}
	// nosemgrep: go.lang.security.audit.net.cookie-missing-secure.cookie-missing-secure -- Secure 依 NODE_ENV 決定，正式環境一定是 true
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
	// nosemgrep: go.lang.security.audit.net.cookie-missing-httponly.cookie-missing-httponly, go.lang.security.audit.net.cookie-missing-secure.cookie-missing-secure -- 這是清除 Cookie，沒有內容，屬性和 Next.js 相同
	resp.Cookies = append(resp.Cookies, &http.Cookie{Name: CookieName, Path: "/", Expires: time.Unix(0, 0)})
}
