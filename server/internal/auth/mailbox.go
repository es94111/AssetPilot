package auth

import "strings"

// Mailbox 整理出信件實際送到的信箱，只用來比對帳本邀請和登入的人。
//
// Gmail 不管使用者名稱裡的點，加號後面的也送到同一個信箱，googlemail.com 就是 gmail.com。其他網域的點與加號可能是不同的人，
// 一律照原樣。不能拿來找帳號、存進 users.email 或比對註冊名單，那些地方要的是完全相同。查詢裡的 CASE 和這裡相同。
func Mailbox(email string) string {
	email = NormalizeEmail(email)
	local, domain, _ := strings.Cut(email, "@")
	if local == "" || domain != "gmail.com" && domain != "googlemail.com" {
		return email
	}
	local, _, _ = strings.Cut(local, "+")
	return strings.ReplaceAll(local, ".", "") + "@gmail.com"
}
