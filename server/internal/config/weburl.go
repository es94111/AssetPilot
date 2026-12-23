package config

import "cmp"

// MailLinkOrigin 是信件連結使用的網站來源，對應 members/route.ts 裡檢查 APP_URL 的規則。
// 不能使用時回傳空字串，此時不可以寄信。
//
// 和 AppOrigin 不同：APP_URL 可以帶路徑，只取來源；非正式環境也接受任何 http 網址。
// 非正式環境沒有設定 APP_URL 時用本機位址，不採用請求的 Host，連結才不會被帶到別的網站。
func MailLinkOrigin(env Env) string {
	raw := env.Get("APP_URL")
	if raw == "" && !env.Production() {
		raw = "http://localhost:" + cmp.Or(env.Get("PORT"), "3000")
	}
	u := parseWebURL(raw)
	if u == nil || (env.Production() && u.Scheme != "https") {
		return ""
	}
	if password, _ := u.User.Password(); u.User.Username() != "" || password != "" {
		return ""
	}
	return u.Scheme + "://" + u.Host
}
