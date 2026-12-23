package appauth

import (
	"cmp"
	"context"
	"net/http"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

// IntegrityCheck 是一次完整性檢查的內容。
type IntegrityCheck struct {
	Token string
	// ExpectedNonce 只在 ConsumeNonce 成功時填入，失敗時改填 InvalidNonce。
	ExpectedNonce string
	// InvalidNonce 代表代碼不是伺服器發的、已過期或用過，一律不通過，不能略過比對。
	InvalidNonce bool
	Context       string // 呼叫的登入方式，例如 google，會寫進登入失敗紀錄
	// Request 用來記下不通過的來源。nil 代表不留登入失敗紀錄。
	Request *http.Request
	User    *auth.LoginUser // 還不知道是誰時為 nil
	Email   string
}

// IntegrityResult 是檢查結果。沒有設定服務帳號時 Configured 為 false，由呼叫端決定是否放行。
type IntegrityResult struct {
	OK         bool
	Configured bool
	Reasons    []string
}

// Configured 對應 isPlayIntegrityConfigured。
func (s *Service) Configured() bool { return s.google.account(s.d) != nil }

// Enforced 對應 isPlayIntegrityEnforced：不通過時是否要擋下登入。
func (s *Service) Enforced() bool {
	return strings.ToLower(jsin.Trim(s.d.Env.Get("PLAY_INTEGRITY_ENFORCE"))) == "true"
}

// Verify 對應 verifyIntegrity，向 Google 解碼並評估 App 送來的 token。
// 任何錯誤都算不通過，不會回傳 error。會對外連線，不可在資料庫交易裡呼叫。
func (s *Service) Verify(ctx context.Context, c IntegrityCheck) IntegrityResult {
	sa := s.google.account(s.d)
	if sa == nil {
		return IntegrityResult{Reasons: []string{"not_configured"}}
	}
	// 使用者中途離開時仍要做完，否則會留下一筆不正確的失敗紀錄。
	v, err := s.google.decode(context.WithoutCancel(ctx), s.d, sa, c.Token)
	if err != nil {
		s.d.Log.Warn("Play Integrity 檢查失敗", "context", c.Context, "err", err)
	}
	reasons := evaluate(v, packageName(s.d.Env), c.ExpectedNonce, c.InvalidNonce)
	out := IntegrityResult{OK: len(reasons) == 0, Configured: true, Reasons: reasons}
	summary := cmp.Or(v, &verdict{})
	s.d.Log.Info("Play Integrity 檢查結果", "context", c.Context, "ok", out.OK, "reasons", reasons,
		"appRecognitionVerdict", summary.AppIntegrity.AppRecognitionVerdict,
		"deviceRecognitionVerdict", summary.DeviceIntegrity.DeviceRecognitionVerdict,
		"appLicensingVerdict", summary.AccountDetails.AppLicensingVerdict)
	if !out.OK && c.Request != nil {
		err := s.d.Auth.RecordLoginAttempt(ctx, c.Request, auth.LoginAttempt{
			User: c.User, Email: c.Email, Method: c.Context, FailureReason: "integrity_" + reasons[0],
		})
		if err != nil { // 與 Node 相同，紀錄寫不進去不影響登入
			s.d.Log.Warn("無法寫入完整性檢查的失敗紀錄", "err", err)
		}
	}
	return out
}

// IssueNonce 對應 issueIntegrityNonce。
func (s *Service) IssueNonce() string {
	nonce := randomToken(24)
	s.nonces.Set(nonce, struct{}{})
	return nonce
}

// ConsumeNonce 對應 consumeIntegrityNonce。同一個代碼只有第一次會得到 true。
func (s *Service) ConsumeNonce(nonce string) bool {
	if n := textx.Len(nonce); n < 20 || n > 200 {
		return false
	}
	_, ok := s.nonces.Take(nonce)
	return ok
}
