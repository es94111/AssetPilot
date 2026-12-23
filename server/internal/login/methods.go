package login

import (
	"context"
	"errors"
)

// LastLoginMethodError 對應 LAST_LOGIN_METHOD_ERROR，RemoveAccountLoginMethod 回傳 LastMethod 時以 400 顯示。
const LastLoginMethodError = "至少保留一種有效的 Google、Apple 或 Passkey 登入方式"

// Method 是要移除的登入方式。Google 和 Apple 直接用下面的變數，Passkey 用 PasskeyMethod。
type Method struct{ provider, credentialID string }

var (
	Google = Method{provider: "google"}
	Apple  = Method{provider: "apple"}
)

// PasskeyMethod 指定一把 Passkey。
func PasskeyMethod(credentialID string) Method { return Method{"passkey", credentialID} }

// Removal 是移除登入方式的結果。
type Removal int

const (
	Missing    Removal = iota // 使用者不存在，或沒有這個登入方式
	LastMethod                // 移除後就沒有有效的登入方式，沒有移除
	Removed
)

// RemoveAccountLoginMethod 對應 removeAccountLoginMethod。自己開交易並鎖住 users 那一列，
// 同時移除最後兩種登入方式時只有一個會成功。不要在其他交易裡呼叫。
func (s *Service) RemoveAccountLoginMethod(ctx context.Context, userID string, m Method) (Removal, error) {
	return Missing, errors.New("尚未完成")
}
