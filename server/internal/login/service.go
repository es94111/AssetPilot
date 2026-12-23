// Package login 處理 Passkey 登入與管理、首次設定、復原碼與復原流程。
//
// 整個程式共用 From(d) 的同一份，挑戰碼和猜測次數才不會各記各的。其他套件會用到：
//
//	login.From(d).RemoveAccountLoginMethod(ctx, userID, login.Google) // 解除綁定，至少留一種登入方式
//	login.From(d).VerifyStepUpReauth(r, id, body)                     // 敏感操作前重新驗證身分
//	login.From(d).EnsureSetupBootstrapToken(ctx)                      // 啟動時建立首次設定憑證
package login

import (
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
)

// Service 保存一次性挑戰碼與猜測次數。
type Service struct {
	d          *core.Deps
	turnstile  *httpapi.Turnstile
	challenges challenges
	recovery   recoveryLimits
	setup      setupLimits
}

// From 取得整個程式共用的 Service。
func From(d *core.Deps) *Service { return core.Shared(d, newService) }

func newService(d *core.Deps) *Service {
	return &Service{
		d: d, turnstile: httpapi.NewTurnstile(d.Env, d.HTTP), challenges: newChallenges(d.Now),
		recovery: newRecoveryLimits(), setup: newSetupLimits(),
	}
}
