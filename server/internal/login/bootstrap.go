package login

import (
	"context"
	"errors"
	"io"
)

// SetupToken 是首次設定憑證。明文不對外公開欄位，只能經由 Print 顯示一次。
type SetupToken struct {
	token     string // 由 SETUP_BOOTSTRAP_TOKEN 指定時是空字串
	ExpiresAt int64  // 毫秒
}

// Print 對應 instrumentation.ts 的啟動訊息。w 要用 os.Stderr：
// 經過 d.Log 會被遮蔽，部署的人就看不到憑證；也不能放進會送到 Sentry 的錯誤。
func (t *SetupToken) Print(w io.Writer) error { return errors.New("尚未完成") }

// EnsureSetupBootstrapToken 對應 ensureSetupBootstrapToken，啟動檢查通過後呼叫一次。
// 已經初始化時回傳 nil。每次呼叫都會換新憑證，先前印出的立即失效。
//
// 過渡期由 Node 啟動時建立並印出，Go 這時不能呼叫，否則 Node 印出的憑證會失效。
func (s *Service) EnsureSetupBootstrapToken(ctx context.Context) (*SetupToken, error) {
	return nil, errors.New("尚未完成")
}
