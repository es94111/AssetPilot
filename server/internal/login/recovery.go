package login

import (
	"context"
	"crypto/rand"
	"encoding/base64"
	"errors"
	"net/http"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/appleauth"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/mcpauth"
	"github.com/es94111/AssetPilot/server/internal/passkey"
	"github.com/es94111/AssetPilot/server/internal/push"
	"github.com/es94111/AssetPilot/server/internal/textx"
	"github.com/es94111/AssetPilot/server/internal/webhooks"
)

// 通過復原碼後只會拿到 recoveryToken，不是登入憑證，除了復原流程以外都不能用。
const (
	recoveryCookie = "recoveryToken"
	recoveryPath   = "/api/auth/recovery"
	recoveryTTL    = 10 * time.Minute

	msgUntrusted   = "不允許的請求來源"
	msgTooMany     = "嘗試次數過多，請稍後再試"
	msgNoRecovery  = "復原工作階段已失效"
	msgWrongCode   = "帳號或復原碼不正確"
	msgCodeUsed    = "復原碼已被使用或失效"
	msgRegisterBad = "Passkey 註冊驗證失敗，請重試"
)

func (s *Service) recoveryVerify(r *http.Request) (*httpapi.Response, error) {
	if !s.trusted(r) {
		return reject(http.StatusForbidden, msgUntrusted)
	}
	body := jsin.Read(r.Body, maxBody)
	email, code := auth.NormalizeEmail(jsin.String(body["email"])), normalizeRecoveryCode(body["code"])
	if email == "" || textx.Len(code) < 16 {
		return reject(http.StatusUnauthorized, msgWrongCode)
	}
	if reason := s.human(r, body); reason != "" {
		return reject(http.StatusForbidden, reason)
	}
	ip := s.d.ClientIP(r)
	if !s.recovery.allow(ip, code) {
		return reject(http.StatusTooManyRequests, msgTooMany)
	}
	userID, codeID, err := s.findCode(r.Context(), email, code)
	if err != nil {
		return nil, err
	}
	token := ""
	if codeID != "" {
		if token, err = s.startRecovery(r.Context(), userID, codeID, ip); err != nil {
			return nil, err
		}
	}
	if token == "" { // 不透露是帳號不存在還是復原碼錯誤
		return reject(http.StatusUnauthorized, msgWrongCode)
	}
	s.auditRecovery(r, userID, "recovery_session_start", "success", nil)
	resp, err := httpapi.JSON(http.StatusOK, struct {
		Success          bool  `json:"success"`
		ExpiresInSeconds int64 `json:"expiresInSeconds"`
	}{true, int64(recoveryTTL / time.Second)})
	if err != nil {
		return nil, err
	}
	// nosemgrep: go.lang.security.audit.net.cookie-missing-secure.cookie-missing-secure -- Secure 依 NODE_ENV 決定，正式環境一定是 true
	resp.Cookies = append(resp.Cookies, &http.Cookie{
		Name: recoveryCookie, Value: token, Path: recoveryPath, MaxAge: int(recoveryTTL / time.Second), Expires: s.d.Now().Add(recoveryTTL),
		HttpOnly: true, Secure: s.d.Env.Production(), SameSite: http.SameSiteStrictMode,
	})
	return resp, nil
}

// findCode 對應 findValidRecoveryCode，只檢查不使用。找不到時 codeID 是空字串。
func (s *Service) findCode(ctx context.Context, email, code string) (userID, codeID string, err error) {
	q := dbq.New(s.d.Store.Pool)
	user, err := q.LoginRecoveryUser(ctx, email)
	if errors.Is(err, pgx.ErrNoRows) || err == nil && user.IsActive == 0 {
		sameHash(hashRecoveryCode(code), hashRecoveryCode("DUMMY")) // 沒有這個帳號時也做一次比對
		return "", "", nil
	} else if err != nil {
		return "", "", err
	}
	rows, err := q.LoginRecoveryCodes(ctx, user.ID)
	if err != nil {
		return "", "", err
	}
	for _, row := range rows { // 找到後不提早結束，回應時間才不會透露是第幾個
		if s.matchRecoveryCode(code, row.CodeHash, row.HashVersion) {
			codeID = row.ID
		}
	}
	return user.ID, codeID, nil
}

// startRecovery 對應 createRecoverySession，先前開始的復原會失效。
// 鎖住使用者後再確認一次復原碼，期間被用掉或作廢時回傳空字串。
func (s *Service) startRecovery(ctx context.Context, userID, codeID, ip string) (string, error) {
	var b [32]byte
	rand.Read(b[:])
	token, id, now := base64.RawURLEncoding.EncodeToString(b[:]), ids.New(), s.d.NowMS()
	usable := false
	err := s.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		q := dbq.New(tx)
		if _, err := q.LoginLockUser(ctx, userID); errors.Is(err, pgx.ErrNoRows) {
			usable = false
			return nil
		} else if err != nil {
			return err
		}
		var err error
		usable, err = openRecovery(ctx, q, dbq.LoginInsertRecoverySessionParams{
			ID: id, UserID: userID, CodeID: codeID, TokenHash: sha256Hex(token), IpAddress: &ip, CreatedAt: now, ExpiresAt: now + recoveryTTL.Milliseconds(),
		})
		return err
	})
	if err != nil || !usable {
		return "", err
	}
	return token, nil
}

// openRecovery 要在鎖住使用者之後呼叫。復原碼已經不能用時回傳 false。
func openRecovery(ctx context.Context, q *dbq.Queries, session dbq.LoginInsertRecoverySessionParams) (bool, error) {
	usable, err := q.LoginRecoveryCodeUsable(ctx, dbq.LoginRecoveryCodeUsableParams{ID: session.CodeID, UserID: session.UserID})
	if err != nil || !usable {
		return false, err
	}
	if err := q.LoginRevokeRecoverySessions(ctx, dbq.LoginRevokeRecoverySessionsParams{Now: session.CreatedAt, UserID: session.UserID}); err != nil {
		return false, err
	}
	return true, q.LoginInsertRecoverySession(ctx, session)
}

// recoverySession 對應 verifyRecoverySession，無效時直接拒絕。
func (s *Service) recoverySession(r *http.Request) (dbq.LoginRecoverySessionRow, error) {
	token := httpapi.CookieValue(r.Header, recoveryCookie)
	if token == "" {
		return dbq.LoginRecoverySessionRow{}, httpapi.Reject(http.StatusUnauthorized, msgNoRecovery)
	}
	row, err := dbq.New(s.d.Store.Pool).LoginRecoverySession(r.Context(), dbq.LoginRecoverySessionParams{TokenHash: sha256Hex(token), Now: s.d.NowMS()})
	if errors.Is(err, pgx.ErrNoRows) {
		err = httpapi.Reject(http.StatusUnauthorized, msgNoRecovery)
	}
	return row, err
}

func (s *Service) recoveryChallenge(r *http.Request) (*httpapi.Response, error) {
	session, err := s.recoverySession(r)
	if err != nil {
		return nil, err
	}
	user, err := dbq.New(s.d.Store.Pool).LoginUser(r.Context(), session.UserID)
	if errors.Is(err, pgx.ErrNoRows) {
		return reject(http.StatusUnauthorized, msgNoRecovery)
	} else if err != nil {
		return nil, err
	}
	key, value := s.challenges.issue(forRecovery, session.UserID, session.ID)
	return httpapi.JSON(http.StatusOK, challengeResponse{Key: key, Challenge: value, User: &challengeUser{user.ID, user.Email, user.Email}})
}

func (s *Service) recoveryComplete(r *http.Request) (*httpapi.Response, error) {
	if !s.trusted(r) {
		return reject(http.StatusForbidden, msgUntrusted)
	}
	recovery, err := s.recoverySession(r)
	if err != nil {
		return nil, err
	}
	ctx, body := r.Context(), jsin.Read(r.Body, maxBody)
	if !jsin.Truthy(body["registration"]) || !jsin.Truthy(body["challengeKey"]) {
		return reject(http.StatusBadRequest, msgNoRegistration)
	}
	issued, ok := s.challenges.take(forRecovery, text(body["challengeKey"]))
	if !ok || issued.binding != recovery.ID || issued.userID != recovery.UserID {
		return reject(http.StatusBadRequest, msgBadChallenge)
	}
	origin := s.origin(r)
	if origin == "" {
		return reject(http.StatusInternalServerError, "伺服器未設定允許的網域，無法驗證 Passkey")
	}
	cred, err := verifyRegistration(body["registration"], issued.value, origin)
	if err != nil {
		s.auditRecovery(r, recovery.UserID, "recovery_complete", "failure", nil)
		return reject(http.StatusBadRequest, msgRegisterBad)
	}
	signer, err := s.d.Auth.Signer(ctx)
	if err != nil {
		return nil, err
	}
	var done recovered
	err = s.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		done, err = s.finishRecovery(ctx, tx, recovery, cred, body)
		if err != nil {
			return err
		}
		done.session, err = signer.CreateSession(ctx, tx, r, done.user.ID, number(done.user.TokenVersion))
		return err
	})
	if errors.Is(err, errCodeUsed) {
		s.auditRecovery(r, recovery.UserID, "recovery_complete", "failure", nil)
		return reject(http.StatusConflict, msgCodeUsed)
	} else if errors.Is(err, errDisabled) {
		s.auditRecovery(r, recovery.UserID, "recovery_complete", "failure", nil)
		return s.loginDisabled(r, done.user)
	} else if err != nil {
		return nil, err
	}
	metadata := map[string]any{
		"removed_passkey_count": done.passkeys, "revoked_api_token_count": done.tokens, "revoked_ai_connection_count": done.connections,
		"unlinked_google": done.google, "disabled_webhook_count": done.webhooks, "removed_push_subscription_count": done.pushes,
	}
	if done.apple {
		metadata["unlinked_apple"] = true
	}
	s.auditRecovery(r, recovery.UserID, "recovery_complete", "success", metadata)
	resp, err := s.signedInAnyway(r, done.user, done.session, &done)
	if err != nil {
		return nil, err
	}
	// 對應 clearRecoveryCookie。標準庫用負數表示 Max-Age=0。
	// nosemgrep: go.lang.security.audit.net.cookie-missing-httponly.cookie-missing-httponly, go.lang.security.audit.net.cookie-missing-secure.cookie-missing-secure -- 這是清除 Cookie，沒有內容
	resp.Cookies = append(resp.Cookies, &http.Cookie{Name: recoveryCookie, Path: recoveryPath, MaxAge: -1})
	return resp, nil
}

type recovered struct {
	user    dbq.User
	session auth.Session
	// 移除的 Passkey、撤銷的 API Token 與 AI 工具連線筆數，只算原本有效的。
	passkeys, tokens, connections int64
	google, apple                 bool // 原本有連結的第三方登入
	webhooks, pushes              int64
}

var (
	errCodeUsed = errors.New("復原碼已被使用")
	errDisabled = errors.New("帳號已停用")
)

// finishRecovery 在同一個交易裡登記新的 Passkey、用掉復原碼，再撤銷原本所有的登入與對外憑證，
// 並解除 Google 和 Apple 連結、停用 Webhook、刪除推播訂閱。先前拿到帳號的人可能已經換成自己的登入帳號、網址和裝置。
// 任何一步失敗都全部還原，復原碼可以再試。
//
// 一開始就鎖住使用者，發出憑證的端點會用 auth.HoldUser 等這把鎖，不會有新的憑證逃過撤銷。
// 這裡不取得諮詢鎖：其他地方都是先諮詢鎖再使用者，反過來會互相等待。
func (s *Service) finishRecovery(ctx context.Context, tx pgx.Tx, session dbq.LoginRecoverySessionRow, cred passkey.Credential, body jsin.Body) (out recovered, err error) {
	q := dbq.New(tx)
	out.user, err = q.LoginLockUser(ctx, session.UserID)
	if errors.Is(err, pgx.ErrNoRows) {
		return out, httpapi.Reject(http.StatusUnauthorized, msgNoUser)
	} else if err != nil {
		return out, err
	}
	if !auth.IsActive(out.user.IsActive) { // 開始復原之後才被停用
		return out, errDisabled
	}
	// 等待使用者鎖期間，另一個復原可能已經讓這次失效，或這次已經到期。
	// 在同一把鎖內重新檢查並消耗工作階段，不能只依賴入口讀到的狀態。
	now := s.d.NowMS()
	used, err := q.LoginFinishRecoverySession(ctx, dbq.LoginFinishRecoverySessionParams{
		Now: now, ID: session.ID, UserID: session.UserID, CodeID: session.CodeID,
	})
	if err != nil {
		return out, err
	}
	if used != 1 {
		return out, httpapi.Reject(http.StatusUnauthorized, msgNoRecovery)
	}
	added, err := insertPasskey(ctx, tx, session.UserID, cred, body["deviceName"], s.d.Now())
	if err != nil {
		return out, err
	}
	if !added {
		return out, httpapi.Reject(http.StatusBadRequest, msgDuplicate)
	}
	// 對應 consumeRecoveryCode。
	n, err := q.LoginUseRecoveryCode(ctx, dbq.LoginUseRecoveryCodeParams{Now: now, ID: session.CodeID, UserID: session.UserID})
	if err != nil {
		return out, err
	}
	if n != 1 {
		return out, errCodeUsed
	}
	if err := q.LoginRevokeUnusedRecoveryCodes(ctx, dbq.LoginRevokeUnusedRecoveryCodesParams{Now: now, UserID: session.UserID}); err != nil {
		return out, err
	}
	if jsin.Truthy(body["removeOtherPasskeys"]) {
		out.passkeys, err = q.LoginDeleteOtherPasskeys(ctx, dbq.LoginDeleteOtherPasskeysParams{UserID: session.UserID, CredentialID: cred.ID})
		if err != nil {
			return out, err
		}
	}
	if out.tokens, err = apitoken.RevokeAll(ctx, tx, session.UserID, now); err != nil {
		return out, err
	}
	if out.connections, err = mcpauth.RevokeAll(ctx, tx, session.UserID, now); err != nil {
		return out, err
	}
	if id := out.user.GoogleID; id != nil && *id != "" {
		out.google = true
		if err := q.LoginUnlinkGoogle(ctx, session.UserID); err != nil {
			return out, err
		}
		out.user.GoogleID = nil // 回應要顯示解除後的狀態
	}
	if id := out.user.AppleID; id != nil && *id != "" {
		if err := q.LoginUnlinkApple(ctx, session.UserID); err != nil {
			return out, err
		}
		out.apple = true
		out.user.AppleID = nil
	}
	if err := appleauth.QueueRevocation(ctx, tx, session.UserID, now); err != nil {
		return out, err
	}
	if out.webhooks, err = webhooks.DisableAll(ctx, tx, session.UserID, now); err != nil {
		return out, err
	}
	if out.pushes, err = push.RemoveAll(ctx, tx, session.UserID); err != nil {
		return out, err
	}
	return out, s.d.Auth.RevokeAllSessions(ctx, tx, session.UserID)
}
