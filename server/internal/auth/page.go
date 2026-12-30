package auth

import (
	"net/http"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

// PageUser 對應 lib/serverAuth.ts 的 ServerUser。
type PageUser struct {
	ID, Email, DisplayName string
	IsAdmin, IsSuperAdmin  bool
	ThemeMode, Timezone    string
}

// RequirePage 對應 requireServerAuth，給網頁使用。沒有登入時回傳轉到 /login 的 httpapi.RejectError。
//
// returnTo 是登入後要回到的位置，沒有就傳空字串。和 API 不同，這裡沿用 Node，不檢查帳號停用。
func (s *Service) RequirePage(r *http.Request, returnTo string) (PageUser, error) {
	login := "/login"
	if safe := SafeReturnTo(returnTo); safe != "" {
		login += "?returnTo=" + encodeURIComponent(safe)
	}
	token := CookieToken(r)
	if token == "" {
		return PageUser{}, redirect(login)
	}
	user, _, reason, err := s.login(r.Context(), token, false)
	if err != nil {
		return PageUser{}, err
	}
	if reason != "" {
		return PageUser{}, redirect(login)
	}
	isAdmin := truthy(user.IsAdmin)
	return PageUser{
		ID: user.ID, Email: user.Email, DisplayName: user.DisplayName,
		IsAdmin: isAdmin, IsSuperAdmin: IsSuperAdmin(isAdmin, text(user.AdminRole)),
		ThemeMode: textOr(user.ThemeMode, "system"), Timezone: textOr(user.Timezone, "Asia/Taipei"),
	}, nil
}

// RequireAdminPage 對應 requireServerAdmin，不是管理員就轉到 /dashboard。
func (s *Service) RequireAdminPage(r *http.Request) (PageUser, error) {
	user, err := s.RequirePage(r, "")
	if err == nil && !user.IsAdmin {
		return PageUser{}, redirect("/dashboard")
	}
	return user, err
}

func redirect(location string) error {
	resp := httpapi.Empty(http.StatusTemporaryRedirect)
	resp.Header.Set("Location", location)
	return &httpapi.RejectError{Response: resp}
}

// SafeReturnTo 對應 safeOAuthReturnTo：只接受站內的授權頁、帳本頁和要再登入一次的設定頁，其他一律回傳空字串。
//
// Node 用 new URL 整理後才比對，所以 /settings\ledgers 或 /x/../settings/ledgers 也會通過。
// 這裡直接拒絕這些寫法，路徑必須完全相同，不必依賴兩種語言的網址解析一致。
func SafeReturnTo(value string) string {
	if textx.Len(value) > 8192 || strings.ContainsFunc(value, func(r rune) bool { return r < 0x20 || r == 0x7f }) {
		return ""
	}
	value, _, _ = strings.Cut(strings.TrimRight(value, " "), "#")
	path, query, _ := strings.Cut(value, "?")
	switch path {
	case "/oauth/authorize", "/settings/ledgers", httpapi.AdminPage, httpapi.AccountPage, httpapi.TransferPage:
	default:
		return ""
	}
	if query == "" {
		return path
	}
	return path + "?" + encodeQuery(query)
}

// encodeQuery 對應 new URL(...).search 的編碼：只處理空白、引號、角括號和非 ASCII 字元。
func encodeQuery(q string) string {
	const hex = "0123456789ABCDEF"
	var b strings.Builder
	for _, c := range []byte(strings.ToValidUTF8(q, "\ufffd")) {
		if c <= ' ' || c >= 0x7f || strings.IndexByte(`"<>'`, c) >= 0 {
			b.Write([]byte{'%', hex[c>>4], hex[c&15]})
		} else {
			b.WriteByte(c)
		}
	}
	return b.String()
}
