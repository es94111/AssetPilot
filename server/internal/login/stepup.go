package login

import (
	"context"
	"errors"
	"net/http"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/passkey"
)

const reauthWindow = 5 * time.Minute

// StepUpReauthResult 對應同名型別。OK 為 false 時照 Node 回應：
//
//	httpapi.RejectBody(result.Status, struct {
//		Error          string `json:"error"`
//		ReauthRequired bool   `json:"reauthRequired"`
//	}{result.Error, result.ReauthRequired})
type StepUpReauthResult struct {
	OK             bool
	Status         int
	Error          string
	ReauthRequired bool
}

func stepUpDenied(status int, message string) (StepUpReauthResult, error) {
	return StepUpReauthResult{Status: status, Error: message, ReauthRequired: true}, nil
}

// Reauth 是新增登入方式與超級管理員的危險操作之前要求的驗證，會原樣送給網頁。
type Reauth string

const (
	ReauthNone    Reauth = "none"    // 不必驗證
	ReauthPasskey Reauth = "passkey" // 用既有的 Passkey 驗證
	ReauthLogin   Reauth = "login"   // 只有 Google 或 Apple，要重新登入
)

// 舊版 App 會直接顯示這些文字，所以要說明下一步。沒有登入方式的人登出就進不來了，不能請他重新登入。
const (
	msgReauth   = "為了安全，請重新登入，並在五分鐘內再操作一次"
	msgNoMethod = "這個帳號還沒有 Google 或 Passkey 可以確認身分，請先在帳號設定新增 Passkey，再操作一次"
)

// AddMethodReauth 回答新增 Passkey 或綁定 Google 之前要怎麼驗證。偷到舊登入的人若能直接新增，
// 就能換掉復原碼、刪掉本人的 Passkey，本人再也進不來。超級管理員的危險操作用同一套規則。
//
// 完全沒有有效登入方式的人沒有東西可以驗證，擋下來就再也登入不了，所以放行。
// 已連結但伺服器沒有啟用的 Google 不算有效，和 RemoveAccountLoginMethod 相同。
func (s *Service) AddMethodReauth(ctx context.Context, id auth.Identity) (Reauth, error) {
	if at, ok := s.verified.Get(id.SessionID); ok && s.within(at) {
		return ReauthNone, nil
	}
	q := dbq.New(s.d.Store.Pool)
	if recent, err := s.recent(ctx, q, id); err != nil || recent {
		return ReauthNone, err
	}
	return s.usableMethod(ctx, q, id.ActorID)
}

// usableMethod 是可以用來確認身分的登入方式，完全沒有時回傳 ReauthNone。
func (s *Service) usableMethod(ctx context.Context, q *dbq.Queries, userID string) (Reauth, error) {
	passkeys, err := q.LoginCountPasskeys(ctx, userID)
	if err != nil || passkeys > 0 {
		return ReauthPasskey, err
	}
	user, err := q.LoginUser(ctx, userID)
	if err != nil {
		return ReauthLogin, err
	}
	if s.googleUsable(user) || s.appleUsable(user) {
		return ReauthLogin, nil
	}
	return ReauthNone, nil
}

// RequireReauth 在需要確認身分的端點呼叫，不通過時拒絕。body 可以附上 VerifyStepUpReauth 需要的內容，
// 驗證通過後，同一次登入五分鐘內不必再確認。內容很大的端點要在讀取之前呼叫，body 傳 nil。更換復原碼和刪除帳號不適用，仍要各自驗證。
// 會寫資料庫，不要在交易裡呼叫。
func (s *Service) RequireReauth(r *http.Request, id auth.Identity, body jsin.Body) error {
	need, err := s.AddMethodReauth(r.Context(), id)
	if err != nil || need == ReauthNone {
		return err
	}
	check, err := s.VerifyStepUpReauth(r, id, body)
	if err != nil {
		return err
	}
	if check.OK {
		s.verified.Set(id.SessionID, s.d.NowMS())
		return nil
	}
	return httpapi.RejectBody(check.Status, struct {
		Error          string `json:"error"`
		ReauthRequired bool   `json:"reauthRequired"`
		Reauth         Reauth `json:"reauth"`
	}{check.Error, check.ReauthRequired, need})
}

// clockSkew 是可以容許的時鐘誤差。登入時間在更遠的未來，代表伺服器的時鐘曾經快了再校正回來，
// 不能當成剛登入，否則那段時間的登入會一直不必驗證。
const clockSkew = time.Minute

func (s *Service) within(at int64) bool {
	elapsed := s.d.NowMS() - at
	return elapsed >= -clockSkew.Milliseconds() && elapsed <= reauthWindow.Milliseconds()
}

// recent 表示五分鐘內登入過。
func (s *Service) recent(ctx context.Context, q *dbq.Queries, id auth.Identity) (bool, error) {
	started, err := q.LoginSessionStartedAt(ctx, dbq.LoginSessionStartedAtParams{ID: id.SessionID, UserID: id.ActorID})
	if errors.Is(err, pgx.ErrNoRows) {
		return false, nil
	}
	return err == nil && s.within(started), err
}

// VerifyStepUpReauth 對應 verifyStepUpReauth：五分鐘內登入過就直接通過，
// 否則 body 要附上 authentication 與 challengeKey（取自 /api/account/passkey/challenge）。
// 沒有任何登入方式的人無法驗證，ReauthRequired 是 false，要先新增 Passkey。
// 檢查的是實際登入的人（id.ActorID）。會寫資料庫，不要在交易裡呼叫。
func (s *Service) VerifyStepUpReauth(r *http.Request, id auth.Identity, body jsin.Body) (StepUpReauthResult, error) {
	const failed = "重新驗證失敗"
	passed := StepUpReauthResult{OK: true, Status: http.StatusOK}
	ctx, q := r.Context(), dbq.New(s.d.Store.Pool)
	if recent, err := s.recent(ctx, q, id); err != nil {
		return StepUpReauthResult{}, err
	} else if recent {
		return passed, nil
	}

	key := text(body["challengeKey"])
	if !jsin.Truthy(body["authentication"]) || key == "" {
		if method, err := s.usableMethod(ctx, q, id.ActorID); err != nil {
			return StepUpReauthResult{}, err
		} else if method == ReauthNone {
			return StepUpReauthResult{Status: http.StatusForbidden, Error: msgNoMethod}, nil
		}
		return stepUpDenied(http.StatusForbidden, msgReauth)
	}
	issued, ok := s.challenges.take(forAccount, key)
	if !ok || !issued.matchesSession(id) {
		return stepUpDenied(http.StatusBadRequest, msgBadChallenge)
	}
	assertion, parseErr := passkey.ParseAssertion(body["authentication"])
	cred, err := q.LoginPasskey(ctx, assertion.ID)
	if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		return StepUpReauthResult{}, err
	}
	origin := s.origin(r)
	if err != nil || cred.UserID != id.ActorID || origin == "" {
		return stepUpDenied(http.StatusForbidden, failed)
	}
	count, err := verify(assertion, parseErr, cred, issued.value, origin)
	if err == nil {
		err = s.d.Store.InTx(ctx, func(tx pgx.Tx) error { return advanceCounter(ctx, tx, cred, count) })
	}
	var no refused
	switch {
	case errors.As(err, &no) || errors.Is(err, errPasskeyGone):
		return stepUpDenied(http.StatusForbidden, failed)
	case err != nil:
		return StepUpReauthResult{}, err
	}
	return passed, nil
}
