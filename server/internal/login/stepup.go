package login

import (
	"errors"
	"net/http"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/passkey"
)

const reauthWindow = 5 * time.Minute

// StepUpReauthResult 對應同名型別。OK 為 false 時照 Node 回應：
//
//	httpapi.RejectBody(result.Status, struct {
//		Error          string `json:"error"`
//		ReauthRequired bool   `json:"reauthRequired"`
//	}{result.Error, true})
type StepUpReauthResult struct {
	OK             bool
	Status         int
	Error          string
	ReauthRequired bool
}

func stepUpDenied(status int, message string) (StepUpReauthResult, error) {
	return StepUpReauthResult{Status: status, Error: message, ReauthRequired: true}, nil
}

// VerifyStepUpReauth 對應 verifyStepUpReauth：五分鐘內登入過就直接通過，
// 否則 body 要附上 authentication 與 challengeKey（取自 /api/account/passkey/challenge）。
// 檢查的是實際登入的人（id.ActorID）。會寫資料庫，不要在交易裡呼叫。
func (s *Service) VerifyStepUpReauth(r *http.Request, id auth.Identity, body jsin.Body) (StepUpReauthResult, error) {
	const failed = "重新驗證失敗"
	passed := StepUpReauthResult{OK: true, Status: http.StatusOK}
	ctx, q := r.Context(), dbq.New(s.d.Store.Pool)
	started, err := q.LoginSessionStartedAt(ctx, dbq.LoginSessionStartedAtParams{ID: id.SessionID, UserID: id.ActorID})
	if err == nil && s.d.NowMS()-started <= reauthWindow.Milliseconds() {
		return passed, nil
	} else if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		return StepUpReauthResult{}, err
	}

	key := text(body["challengeKey"])
	if !jsin.Truthy(body["authentication"]) || key == "" {
		return stepUpDenied(http.StatusForbidden, "需要重新驗證身分")
	}
	issued, ok := s.challenges.take(forAccount, key)
	if !ok || issued.userID != id.ActorID {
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
