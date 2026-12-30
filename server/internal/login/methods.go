package login

import (
	"context"
	"errors"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/appleauth"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/dbq"
)

// LastLoginMethodError 對應 LAST_LOGIN_METHOD_ERROR，RemoveAccountLoginMethod 回傳 LastMethod 時以 400 顯示。
const LastLoginMethodError = "至少保留一種有效的 Google 或 Passkey 登入方式"

// Method 是要移除的登入方式。Google 和 Apple 直接用下面的變數，Passkey 用 PasskeyMethod。
type Method struct{ provider, credentialID string }

var (
	Google = Method{provider: "google"}
	Apple  = Method{provider: "apple"}
)

// PasskeyMethod 指定一把 Passkey。
func PasskeyMethod(credentialID string) Method { return Method{"passkey", credentialID} }

// Removal 是移除登入方式的結果。
type Removal int

const (
	Missing    Removal = iota // 使用者不存在，或沒有這個登入方式
	LastMethod                // 移除後就沒有有效的登入方式，沒有移除
	Removed
)

// RemoveAccountLoginMethod 對應 removeAccountLoginMethod。自己開交易並鎖住 users 那一列，
// 同時移除最後兩種登入方式時只有一個會成功。不要在其他交易裡呼叫。
func (s *Service) RemoveAccountLoginMethod(ctx context.Context, userID string, m Method) (Removal, error) {
	return s.removeAccountLoginMethod(ctx, userID, m, nil)
}

func (s *Service) RemoveAppleForSession(ctx context.Context, id auth.Identity) (Removal, error) {
	return s.removeAccountLoginMethod(ctx, id.ActorID, Apple, &id)
}

func (s *Service) removeAccountLoginMethod(ctx context.Context, userID string, m Method, id *auth.Identity) (Removal, error) {
	result := Missing
	err := s.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		user, err := dbq.New(tx).LoginLockUser(ctx, userID)
		if errors.Is(err, pgx.ErrNoRows) {
			result = Missing
			return nil
		} else if err != nil {
			return err
		}
		if id != nil {
			if err := auth.HoldLogin(ctx, tx, *id); err != nil {
				return err
			}
		}
		result, err = s.removeLocked(ctx, dbq.New(tx), user, m)
		if err == nil && m == Apple && result == Removed {
			return appleauth.QueueRevocation(ctx, tx, userID, s.d.NowMS())
		}
		return err
	})
	if err != nil {
		return Missing, err
	}
	return result, nil
}

func linked(v *string) bool { return v != nil && *v != "" }

// googleUsable 表示這個人能用 Google 登入。已綁定但伺服器沒有啟用時不能算數，否則使用者會登入不了。
func (s *Service) googleUsable(user dbq.User) bool {
	return linked(user.GoogleID) && s.d.Env.Get("GOOGLE_CLIENT_ID") != "" && s.d.Env.Get("GOOGLE_CLIENT_SECRET") != ""
}

func (s *Service) appleUsable(user dbq.User) bool {
	apple := config.AppleLogin(s.d.Env)
	return linked(user.AppleID) && (apple.NativeEnabled() || apple.WebEnabled())
}

func (s *Service) removeLocked(ctx context.Context, q *dbq.Queries, user dbq.User, m Method) (Removal, error) {
	remaining, err := q.LoginCountPasskeys(ctx, user.ID)
	if err != nil {
		return Missing, err
	}
	google := linked(user.GoogleID)
	if m != Google && s.googleUsable(user) {
		remaining++
	}

	appleUsable := s.appleUsable(user)
	if m != Apple && appleUsable {
		remaining++
	}

	var exists bool
	var remove func() error
	switch m.provider {
	case Google.provider:
		exists, remove = google, func() error { return q.LoginUnlinkGoogle(ctx, user.ID) }
	case Apple.provider:
		if !linked(user.AppleID) {
			return Missing, nil
		}
		if !appleUsable {
			return Removed, q.LoginUnlinkApple(ctx, user.ID)
		}
		if remaining == 0 {
			return LastMethod, nil
		}
		exists, remove = true, func() error { return q.LoginUnlinkApple(ctx, user.ID) }
	default:
		remaining--
		_, err := q.LoginLockPasskey(ctx, dbq.LoginLockPasskeyParams{CredentialID: m.credentialID, UserID: user.ID})
		if err != nil && !errors.Is(err, pgx.ErrNoRows) {
			return Missing, err
		}
		exists, remove = err == nil, func() error {
			_, err := q.LoginDeletePasskey(ctx, dbq.LoginDeletePasskeyParams{CredentialID: m.credentialID, UserID: user.ID})
			return err
		}
	}
	switch {
	case !exists:
		return Missing, nil
	case remaining == 0:
		return LastMethod, nil
	}
	return Removed, remove()
}
