package login

import (
	"errors"
	"net/http"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/jsin"
)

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

// VerifyStepUpReauth 對應 verifyStepUpReauth：五分鐘內登入過就直接通過，
// 否則 body 要附上 authentication 與 challengeKey（取自 /api/account/passkey/challenge）。
// 檢查的是實際登入的人（id.ActorID）。會寫資料庫，不要在交易裡呼叫。
func (s *Service) VerifyStepUpReauth(r *http.Request, id auth.Identity, body jsin.Body) (StepUpReauthResult, error) {
	return StepUpReauthResult{}, errors.New("尚未完成")
}
