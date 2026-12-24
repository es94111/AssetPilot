package login

import (
	"context"
	"errors"
	"net/http"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/obs"
	"github.com/es94111/AssetPilot/server/internal/passkey"
	"github.com/es94111/AssetPilot/server/internal/userdefaults"
)

type setupStatusBody struct {
	Required    bool `json:"required"`
	TokenActive bool `json:"tokenActive"`
}

// setupStatus 查不到時照 Node 回報不需要初始化。這只影響畫面，建立管理員時會再檢查。
func (s *Service) setupStatus(r *http.Request) (*httpapi.Response, error) {
	var out setupStatusBody
	required, err := s.d.Auth.SetupRequired(r.Context(), s.d.Store.Pool)
	if err == nil && required {
		var state dbq.LoginSetupStateRow
		state, err = dbq.New(s.d.Store.Pool).LoginSetupState(r.Context())
		if err == nil || errors.Is(err, pgx.ErrNoRows) {
			out, err = setupStatusBody{true, state.TokenHash != "" && usableSetup(state, s.d.NowMS())}, nil
		}
	}
	if err != nil {
		s.d.Log.Error("讀不到初始化狀態", "err", err)
	}
	return httpapi.JSON(http.StatusOK, out)
}

// setupOpen 是兩個初始化端點共同的檢查。使用者數是 0 不代表可以初始化，之後還要核對憑證。
func (s *Service) setupOpen(r *http.Request, action string) error {
	if !s.trusted(r) {
		return httpapi.Reject(http.StatusForbidden, msgUntrusted)
	}
	required, err := s.d.Auth.SetupRequired(r.Context(), s.d.Store.Pool)
	if err != nil {
		return err
	}
	if !required {
		return httpapi.Reject(http.StatusNotFound, "系統已完成初始化")
	}
	if !s.setup.allow(s.d.ClientIP(r)) {
		return s.setupFailed(r, action, "rate_limited", http.StatusTooManyRequests, msgTooMany)
	}
	return nil
}

func (s *Service) setupFailed(r *http.Request, action, reason string, status int, message string) error {
	s.auditSetup(r, action, "failure", "", map[string]any{"reason": reason})
	return httpapi.Reject(status, message)
}

func (s *Service) auditSetup(r *http.Request, action, result, userID string, metadata any) {
	ip, agent := s.d.Audit.Client(r)
	s.d.Audit.WriteOperation(r.Context(), audit.Entry{UserID: userID, Action: action, Result: result, IPAddress: ip, UserAgent: agent, Metadata: metadata})
}

const msgBadSetupToken = "初始化憑證不正確或已失效"

func (s *Service) setupChallenge(r *http.Request) (*httpapi.Response, error) {
	const action = "setup_challenge"
	if err := s.setupOpen(r, action); err != nil {
		return nil, err
	}
	body := jsin.Read(r.Body, maxBody)
	tokenHash, err := s.verifySetupToken(r.Context(), body["token"])
	if err != nil {
		return nil, err
	}
	if tokenHash == "" {
		return nil, s.setupFailed(r, action, "invalid_token", http.StatusUnauthorized, msgBadSetupToken)
	}
	who, problem := checkSetupIdentity(body["email"], body["displayName"])
	if problem != "" {
		return reject(http.StatusBadRequest, problem)
	}
	userID := ids.New()
	key, value := s.challenges.issue(forSetup, userID, tokenHash)
	return httpapi.JSON(http.StatusOK, challengeResponse{Key: key, Challenge: value, User: &challengeUser{userID, who.email, who.displayName}})
}

func (s *Service) setupRegister(r *http.Request) (*httpapi.Response, error) {
	const action = "setup_complete"
	if err := s.setupOpen(r, action); err != nil {
		return nil, err
	}
	ctx, body := r.Context(), jsin.Read(r.Body, maxBody)
	if !jsin.Truthy(body["registration"]) || !jsin.Truthy(body["challengeKey"]) {
		return reject(http.StatusBadRequest, msgNoRegistration)
	}
	tokenHash, err := s.verifySetupToken(ctx, body["token"])
	if err != nil {
		return nil, err
	}
	if tokenHash == "" {
		return nil, s.setupFailed(r, action, "invalid_token", http.StatusUnauthorized, msgBadSetupToken)
	}
	issued, ok := s.challenges.take(forSetup, text(body["challengeKey"]))
	if !ok || issued.binding != tokenHash {
		return nil, s.setupFailed(r, action, "invalid_challenge", http.StatusBadRequest, msgBadChallenge)
	}
	who, problem := checkSetupIdentity(body["email"], body["displayName"])
	if problem != "" {
		return reject(http.StatusBadRequest, problem)
	}
	origin := s.origin(r)
	if origin == "" {
		return reject(http.StatusInternalServerError, msgNoOrigin)
	}
	cred, err := verifyRegistration(body["registration"], issued.value, origin)
	if err != nil {
		return nil, s.setupFailed(r, action, "passkey_verification_failed", http.StatusBadRequest, msgRegisterBad)
	}
	signer, err := s.d.Auth.Signer(ctx)
	if err != nil {
		return nil, err
	}
	var user dbq.User
	var session auth.Session
	err = s.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		user, err = s.createAdmin(ctx, tx, tokenHash, issued.userID, who, cred, body["deviceName"])
		if err != nil {
			return err
		}
		session, err = signer.CreateSession(ctx, tx, r, user.ID, 0)
		return err
	})
	var no setupError
	if errors.As(err, &no) {
		return nil, s.setupFailed(r, action, no.code, no.status, no.message)
	} else if err != nil {
		s.d.Log.Error("首次設定失敗", "err", err)
		obs.Capture(r, err)
		return nil, s.setupFailed(r, action, "internal_error", http.StatusInternalServerError, "初始化失敗，請重試")
	}
	s.auditSetup(r, action, "success", user.ID, nil)
	return s.signedInAnyway(r, user, session, nil)
}

// setupError 對應 SetupError。
type setupError struct {
	message string
	status  int
	code    string
}

func (e setupError) Error() string { return e.message }

// createAdmin 對應 completeSetup：先搶下憑證，再建立管理員、Passkey 與預設資料。
// 搶下憑證的 UPDATE 會鎖住那一列，同時完成初始化的其他請求等到結果後影響 0 筆。
func (s *Service) createAdmin(ctx context.Context, tx pgx.Tx, tokenHash, userID string, who setupIdentity, cred passkey.Credential, deviceName any) (user dbq.User, err error) {
	q := dbq.New(tx)
	n, err := q.LoginFinishSetup(ctx, dbq.LoginFinishSetupParams{Now: s.d.NowMS(), TokenHash: tokenHash})
	if err != nil {
		return user, err
	}
	if n != 1 {
		return user, setupError{"初始化憑證已被使用或失效", http.StatusConflict, "token_unavailable"}
	}
	users, err := auth.UserCount(ctx, tx)
	if err != nil {
		return user, err
	}
	if users > 0 {
		return user, setupError{"系統已初始化", http.StatusConflict, "already_initialised"}
	}
	added, err := insertPasskey(ctx, tx, userID, cred, deviceName, s.d.Now())
	if err != nil {
		return user, err
	}
	if !added {
		return user, setupError{msgDuplicate, http.StatusBadRequest, "duplicate_credential"}
	}
	user, err = q.LoginInsertAdmin(ctx, dbq.LoginInsertAdminParams{
		ID: userID, Email: who.email, PasswordHash: "disabled:" + ids.New(), DisplayName: who.displayName, CreatedAt: new(userdefaults.Today(s.d.Now())),
	})
	if err != nil {
		return user, err
	}
	return user, userdefaults.Create(ctx, tx, userID, s.d.Now())
}
