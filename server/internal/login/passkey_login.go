package login

import (
	"context"
	"errors"
	"math"
	"net/http"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/passkey"
	"github.com/es94111/AssetPilot/server/internal/userdefaults"
)

const (
	msgBadChallenge = "Challenge 已過期或無效，請重試"
	msgNoOrigin     = "伺服器未設定允許的網域（ALLOWED_ORIGINS），無法驗證 Passkey"
	msgNoUser       = "使用者不存在"
	msgNoCredential = "找不到對應的 Passkey 憑證"
	msgDisabled     = "帳號已停用，請聯繫管理員"
)

type challengeResponse struct {
	Key       string         `json:"key"`
	Challenge string         `json:"challenge"`
	User      *challengeUser `json:"user,omitzero"`
	Reauth    Reauth         `json:"reauth,omitzero"`
}

// challengeUser 是瀏覽器建立 Passkey 時顯示的帳號。
type challengeUser struct {
	ID          string `json:"id"`
	Name        string `json:"name"`
	DisplayName string `json:"displayName"`
}

func (s *Service) loginChallenge(*http.Request) (*httpapi.Response, error) {
	key, value := s.challenges.issue(forLogin, "", "")
	return httpapi.JSON(http.StatusOK, challengeResponse{Key: key, Challenge: value})
}

// refused 是 Passkey 沒有通過驗證，文字會顯示給使用者。
type refused struct{ error }

func (e refused) Unwrap() error { return e.error }

var errPasskeyGone = errors.New("這把 Passkey 已被移除")

func (s *Service) passkeyLogin(r *http.Request) (*httpapi.Response, error) {
	if !s.trusted(r) {
		return reject(http.StatusForbidden, "不被信任的請求來源")
	}
	ctx, body := r.Context(), jsin.Read(r.Body, maxBody)
	if !jsin.Truthy(body["authentication"]) || !jsin.Truthy(body["challengeKey"]) {
		return reject(http.StatusBadRequest, "缺少認證資料")
	}
	if reason := s.human(r, body); reason != "" {
		return s.loginFailed(r, nil, "turnstile_failed", http.StatusForbidden, reason)
	}
	issued, ok := s.challenges.take(forLogin, text(body["challengeKey"]))
	if !ok {
		return reject(http.StatusBadRequest, msgBadChallenge)
	}

	assertion, parseErr := passkey.ParseAssertion(body["authentication"])
	q := dbq.New(s.d.Store.Pool)
	cred, err := q.LoginPasskey(ctx, assertion.ID)
	if errors.Is(err, pgx.ErrNoRows) {
		return s.loginFailed(r, nil, "credential_not_found", http.StatusUnauthorized, msgNoCredential)
	} else if err != nil {
		return nil, err
	}
	user, err := q.LoginUser(ctx, cred.UserID)
	switch {
	case errors.Is(err, pgx.ErrNoRows):
		return reject(http.StatusUnauthorized, msgNoUser)
	case err != nil:
		return nil, err
	case !auth.IsActive(user.IsActive):
		return s.loginDisabled(r, user)
	}
	origin := s.origin(r)
	if origin == "" {
		return reject(http.StatusInternalServerError, msgNoOrigin)
	}
	count, err := verify(assertion, parseErr, cred, issued.value, origin)
	if err != nil {
		return s.loginRefused(r, user, err)
	}

	signer, err := s.d.Auth.Signer(ctx) // 會查資料庫，要在交易之前取得
	if err != nil {
		return nil, err
	}
	var session auth.Session
	err = s.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		s.backfill(ctx, tx, cred.UserID)
		if user, err = dbq.New(tx).LoginShareUser(ctx, cred.UserID); err != nil {
			return err
		}
		if !auth.IsActive(user.IsActive) {
			return nil // 驗證期間被停用，交易外再記錄與拒絕
		}
		if err := advanceCounter(ctx, tx, cred, count); err != nil {
			return err
		}
		session, err = signer.CreateSession(ctx, tx, r, user.ID, number(user.TokenVersion))
		return err
	})
	var no refused
	switch {
	case errors.Is(err, pgx.ErrNoRows):
		return reject(http.StatusUnauthorized, msgNoUser)
	case errors.Is(err, errPasskeyGone):
		return s.loginFailed(r, nil, "credential_not_found", http.StatusUnauthorized, msgNoCredential)
	case errors.As(err, &no):
		return s.loginRefused(r, user, no)
	case err != nil:
		return nil, err
	case !auth.IsActive(user.IsActive):
		return s.loginDisabled(r, user)
	}
	return s.signedIn(r, user, session)
}

// backfill 補回缺少的預設分類。失敗時只還原這一段並記錄，不影響登入，和 Node 相同。
// 要最先呼叫：它會取得 categories 鎖，順序排在資料列的鎖之前。
func (s *Service) backfill(ctx context.Context, tx pgx.Tx, userID string) {
	err := pgx.BeginFunc(ctx, tx, func(part pgx.Tx) error {
		_, err := userdefaults.Backfill(ctx, part, userID)
		return err
	})
	if err != nil {
		s.d.Log.Error("補回預設分類失敗", "userId", userID, "err", err)
	}
}

// verify 核對登入簽章，錯誤一律是 refused。
func verify(a passkey.Assertion, parseErr error, cred dbq.PasskeyCredential, challenge, origin string) (uint32, error) {
	if parseErr != nil {
		return 0, refused{parseErr}
	}
	count, err := passkey.Verify(a, passkey.Credential{
		ID: cred.CredentialID, PublicKey: cred.PublicKey, Algorithm: cred.Algorithm, Counter: counter(number(cred.Counter)),
	}, challenge, origin)
	if err != nil {
		return 0, refused{err}
	}
	return count, nil
}

func counter(v int64) uint32 { return uint32(min(max(v, 0), math.MaxUint32)) } //nolint:gosec // 已限制範圍

// advanceCounter 鎖住這把 Passkey，用最新的計數器再檢查一次才寫入。
// 只用驗證前讀到的值，複製出來的 Passkey 同時登入就會一起通過。
func advanceCounter(ctx context.Context, tx pgx.Tx, cred dbq.PasskeyCredential, count uint32) error {
	q := dbq.New(tx)
	stored, err := q.LoginLockPasskey(ctx, dbq.LoginLockPasskeyParams{CredentialID: cred.CredentialID, UserID: cred.UserID})
	if errors.Is(err, pgx.ErrNoRows) {
		return errPasskeyGone
	} else if err != nil {
		return err
	}
	if err := passkey.CheckCounter(count, counter(stored)); err != nil {
		return refused{err}
	}
	return q.LoginSetPasskeyCounter(ctx, dbq.LoginSetPasskeyCounterParams{Counter: new(int64(count)), CredentialID: cred.CredentialID})
}

// loginFailed 記錄失敗的登入後拒絕。
func (s *Service) loginFailed(r *http.Request, user *auth.LoginUser, reason string, status int, message string) (*httpapi.Response, error) {
	err := s.d.Auth.RecordLoginAttempt(r.Context(), r, auth.LoginAttempt{User: user, Method: "passkey", FailureReason: reason})
	if err != nil {
		return nil, err
	}
	return reject(status, message)
}

func (s *Service) loginRefused(r *http.Request, user dbq.User, err error) (*httpapi.Response, error) {
	s.d.Log.Warn("Passkey 驗證失敗", "err", err)
	who := loginUser(user)
	return s.loginFailed(r, &who, "verification_failed", http.StatusUnauthorized, "Passkey 驗證失敗："+err.Error())
}

// loginDisabled 照 Node 只記錄信箱，不記錄使用者。
func (s *Service) loginDisabled(r *http.Request, user dbq.User) (*httpapi.Response, error) {
	err := s.d.Auth.RecordLoginAttempt(r.Context(), r, auth.LoginAttempt{Email: user.Email, Method: "passkey", FailureReason: "account_disabled"})
	if err != nil {
		return nil, err
	}
	return reject(http.StatusForbidden, msgDisabled)
}
