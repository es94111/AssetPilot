// Package login 處理 Passkey 登入與管理、首次設定、復原碼與復原流程。
//
// 整個程式共用 From(d) 的同一份，挑戰碼和猜測次數才不會各記各的。其他套件會用到：
//
//	login.From(d).RemoveAccountLoginMethod(ctx, userID, login.Google) // 解除綁定，至少留一種登入方式
//	login.From(d).VerifyStepUpReauth(r, id, body)                     // 敏感操作前重新驗證身分
//	login.From(d).RequireReauth(r, id, body)                          // 新增登入方式、超級管理員的危險操作前重新驗證身分
//	login.From(d).EnsureSetupBootstrapToken(ctx)                      // 啟動時建立首次設定憑證
package login

import (
	"errors"
	"net/http"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
)

const maxBody = 10 << 20

// Service 保存一次性挑戰碼與猜測次數。
type Service struct {
	d          *core.Deps
	turnstile  *httpapi.Turnstile
	challenges challenges
	verified   *httpapi.TTLMap[string, int64] // 剛用 Passkey 重新驗證過的登入與時間，見 RequireReauth
	recovery   recoveryLimits
	setup      setupLimits
}

// From 取得整個程式共用的 Service。
func From(d *core.Deps) *Service { return core.Shared(d, newService) }

func newService(d *core.Deps) *Service {
	return &Service{
		d: d, turnstile: httpapi.NewTurnstile(d.Env, d.HTTP), challenges: newChallenges(d.Now),
		verified: httpapi.NewTTLMap[string, int64](reauthWindow, maxChallenges, d.Now),
		recovery: newRecoveryLimits(), setup: newSetupLimits(),
	}
}

// RegisterLogin 登記登入、復原與首次設定，群組名稱 login。
func RegisterLogin(rt *httpapi.Router, d *core.Deps) {
	s := From(d)
	rt.API("login", "GET /api/auth/passkey/challenge", s.loginChallenge)
	rt.API("login", "POST /api/auth/passkey/login", s.passkeyLogin)
	rt.API("login", "POST /api/auth/recovery/verify", noStore(s.recoveryVerify))
	rt.API("login", "GET /api/auth/recovery/challenge", noStore(s.recoveryChallenge))
	rt.API("login", "POST /api/auth/recovery/complete", noStore(s.recoveryComplete))
	rt.API("login", "GET /api/setup/status", noStore(s.setupStatus))
	rt.API("login", "POST /api/setup/passkey/challenge", noStore(s.setupChallenge))
	rt.API("login", "POST /api/setup/passkey/register", noStore(s.setupRegister))
	rt.API("login", "GET /api/passkeys", d.Access.User(s.listPasskeys))
	rt.API("login", "DELETE /api/passkeys/{id}", d.Access.User(s.deletePasskey))
}

// RegisterAccount 登記 Passkey 與復原碼的管理，群組名稱 account。
func RegisterAccount(rt *httpapi.Router, d *core.Deps) {
	s := From(d)
	rt.API("account", "GET /api/account/passkeys", d.Access.User(s.listPasskeys))
	rt.API("account", "GET /api/account/passkey/challenge", d.Access.User(s.accountChallenge))
	rt.API("account", "POST /api/account/passkey/register", d.Access.User(s.registerPasskey))
	rt.API("account", "PUT /api/account/passkey/{id}", d.Access.User(s.renamePasskey))
	rt.API("account", "DELETE /api/account/passkey/{id}", d.Access.User(s.deletePasskey))
	rt.API("account", "GET /api/account/recovery-codes", d.Access.User(s.recoveryStatus))
	rt.API("account", "POST /api/account/recovery-codes", d.Access.User(s.recoveryRegenerate))
}

// noStore 讓成功和拒絕的回應都不留在快取。
func noStore(h httpapi.Handler) httpapi.Handler {
	return func(r *http.Request) (*httpapi.Response, error) {
		resp, err := h(r)
		var reject *httpapi.RejectError
		if errors.As(err, &reject) {
			reject.Response.Header.Set("Cache-Control", "no-store")
		} else if err == nil {
			resp.Header.Set("Cache-Control", "no-store")
		}
		return resp, err
	}
}

type success struct {
	Success bool `json:"success"`
}

func reject(status int, message string) (*httpapi.Response, error) {
	return nil, httpapi.Reject(status, message)
}

func text(v any) string { s, _ := v.(string); return s }

func number(v *int64) int64 {
	if v == nil {
		return 0
	}
	return *v
}

// origin 是驗證 Passkey 時預期的來源，空字串代表伺服器沒有設定，必須拒絕。
func (s *Service) origin(r *http.Request) string {
	origin, _ := config.PasskeyOrigin(s.d.Env, httpapi.Header(r.Header, "Origin"))
	return origin
}

func (s *Service) trusted(r *http.Request) bool {
	return config.SignInOrigin(s.d.Env, r.Header)
}

// human 檢查真人驗證，通過或沒有啟用時回傳空字串。會對外連線，不能在交易裡呼叫。
func (s *Service) human(r *http.Request, body jsin.Body) string {
	if s.turnstile.SiteKey == "" {
		return ""
	}
	token := jsin.String(body["turnstileToken"])
	if token == "" {
		token = jsin.String(body["cf-turnstile-response"])
	}
	return s.turnstile.Verify(r.Context(), token, s.d.ClientIP(r), "login")
}

type loginResponse struct {
	User         auth.PublicUser   `json:"user"`
	CurrentLogin *auth.LoginRecord `json:"currentLogin"`
	// 以下只有復原流程會回傳。
	Removed            *int64 `json:"removedPasskeys,omitzero"`
	RevokedTokens      *int64 `json:"revokedApiTokens,omitzero"`
	RevokedConnections *int64 `json:"revokedAiConnections,omitzero"`
	UnlinkedGoogle     *bool  `json:"unlinkedGoogle,omitzero"`
	UnlinkedApple      bool   `json:"unlinkedApple,omitzero"`
	DisabledWebhooks   *int64 `json:"disabledWebhooks,omitzero"`
	RemovedPushes      *int64 `json:"removedPushSubscriptions,omitzero"`
}

func loginUser(u dbq.User) auth.LoginUser {
	return auth.LoginUser{ID: u.ID, Email: u.Email, IsAdmin: number(u.IsAdmin) != 0}
}

// signedIn 寫入登入紀錄並回應登入成功。工作階段的交易要先提交。
// 紀錄寫不進去就不送出 Cookie，和 Node 相同，不讓沒有紀錄的登入成立。
func (s *Service) signedIn(r *http.Request, user dbq.User, session auth.Session) (*httpapi.Response, error) {
	current, err := s.recordSignIn(r, user)
	if err != nil {
		return nil, err
	}
	return s.welcome(user, session, current, nil)
}

// signedInAnyway 用在不能重來的操作：復原碼或首次設定的憑證已經用掉，新的 Passkey 也能登入了。
// 這時回報失敗只會讓人以為要重新開始，所以紀錄寫不進去時照樣回成功，只寫進伺服器紀錄。
func (s *Service) signedInAnyway(r *http.Request, user dbq.User, session auth.Session, recovery *recovered) (*httpapi.Response, error) {
	current, err := s.recordSignIn(r, user)
	if err != nil {
		s.d.Log.Error("登入已經生效，但登入紀錄寫不進去", "userId", user.ID, "err", err)
	}
	return s.welcome(user, session, current, recovery)
}

func (s *Service) recordSignIn(r *http.Request, user dbq.User) (*auth.LoginRecord, error) {
	who := loginUser(user)
	current, err := s.d.Auth.RecordLogin(r.Context(), r, who, "passkey")
	if err != nil {
		return nil, err
	}
	return current, s.d.Auth.RecordLoginAttempt(r.Context(), r, auth.LoginAttempt{User: &who, Method: "passkey", Success: true})
}

func (s *Service) welcome(user dbq.User, session auth.Session, current *auth.LoginRecord, recovery *recovered) (*httpapi.Response, error) {
	body := loginResponse{User: auth.FormatUser(user), CurrentLogin: current}
	if recovery != nil {
		body.Removed, body.RevokedTokens, body.RevokedConnections = &recovery.passkeys, &recovery.tokens, &recovery.connections
		body.UnlinkedGoogle, body.DisabledWebhooks, body.RemovedPushes = &recovery.google, &recovery.webhooks, &recovery.pushes
		body.UnlinkedApple = recovery.apple
	}
	resp, err := httpapi.JSON(http.StatusOK, body)
	if err != nil {
		return nil, err
	}
	s.d.Auth.SetCookie(resp, session.Token)
	return resp, nil
}
