package apitoken

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"errors"
	"fmt"
	"net/http"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

const (
	tokenPrefix = "ap_api_"
	maxActive   = 20
	maxName     = 100
	defaultTTL  = 90 * 24 * time.Hour
	// lockDomain 是 store.LockOwner 的名稱，擁有者是權杖所屬的使用者。
	lockDomain = "api-tokens"
)

// newToken 對應 generateApiToken。
func newToken() string {
	var b [32]byte
	rand.Read(b[:])
	return tokenPrefix + base64.RawURLEncoding.EncodeToString(b[:])
}

// hashToken 對應 hashApiToken。資料庫只存這個值，不能改，否則現有權杖全部失效。
func hashToken(plaintext string) string {
	sum := sha256.Sum256([]byte(plaintext))
	return hex.EncodeToString(sum[:])
}

// displayPrefix 對應 tokenPrefix，只給清單辨認用。
func displayPrefix(plaintext string) string { return plaintext[:min(len(plaintext), 14)] }

// verify 對應 verifyApiToken，不通過時 ok 是 false。通過時每次都更新最近使用時間。
func (s *Service) verify(ctx context.Context, plaintext string) (token Token, ok bool, err error) {
	q := dbq.New(s.d.Store.Pool)
	row, err := q.ApiTokenByHash(ctx, hashToken(plaintext))
	if errors.Is(err, pgx.ErrNoRows) {
		return Token{}, false, nil
	}
	if err != nil {
		return Token{}, false, err
	}
	now := s.d.NowMS()
	if !auth.IsActive(row.IsActive) || status(row.RevokedAt, row.ExpiresAt, now) != "active" {
		return Token{}, false, nil
	}
	if err := q.ApiTokenTouch(ctx, dbq.ApiTokenTouchParams{NowMs: now, ID: row.ID}); err != nil {
		return Token{}, false, err
	}
	return Token{ID: row.ID, UserID: row.UserID, Name: row.Name, Scopes: storedScopes(row.Scopes)}, true, nil
}

// status 對應 deriveStatus。到期時間是 0 代表不會到期。
func status(revokedAt, expiresAt *int64, now int64) string {
	switch expires := value(expiresAt); {
	case value(revokedAt) != 0:
		return "revoked"
	case expires != 0 && expires < now:
		return "expired"
	}
	return "active"
}

func value(v *int64) int64 {
	if v == nil {
		return 0
	}
	return *v
}

// create 對應 createApiToken。expiresAt 是 0 時預設 90 天後到期。
// secret 是權杖原文，只能放進這一次的回應，不能寫入紀錄。
func (s *Service) create(ctx context.Context, by auth.Identity, name string, scopes any, expiresAt int64) (row dbq.ApiTokenListRow, secret string, err error) {
	name = jsin.Trim(name)
	if n := textx.Len(name); n == 0 || n > maxName {
		return row, "", Invalid(fmt.Sprintf("名稱必須為 1~%d 字元", maxName))
	}
	granted, err := ParseScopes(scopes)
	if err != nil {
		return row, "", err
	}
	now := s.d.NowMS()
	if expiresAt == 0 {
		expiresAt = now + defaultTTL.Milliseconds()
	} else if expiresAt <= now {
		return row, "", Invalid("到期時間必須為未來時間")
	}
	secret = newToken()
	row = dbq.ApiTokenListRow{
		Name: name, TokenPrefix: displayPrefix(secret), Scopes: joinScopes(granted), CreatedAt: now, ExpiresAt: &expiresAt,
	}
	err = s.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		if err := store.LockOwner(ctx, tx, lockDomain, by.OwnerID); err != nil {
			return err
		}
		if err := auth.HoldLogin(ctx, tx, by); err != nil {
			return err
		}
		q := dbq.New(tx)
		active, err := q.ApiTokenCountActive(ctx, dbq.ApiTokenCountActiveParams{UserID: by.OwnerID, NowMs: now})
		if err != nil {
			return err
		}
		if active >= maxActive {
			return &Error{
				Message: fmt.Sprintf("啟用中的 API Token 已達上限（%d 組），請先撤銷既有 Token 再新增", maxActive),
				Status:  http.StatusBadRequest, Code: "TokenLimitReached",
			}
		}
		row.ID = ids.New()
		return q.ApiTokenInsert(ctx, dbq.ApiTokenInsertParams{
			ID: row.ID, UserID: by.OwnerID, Name: row.Name, TokenHash: hashToken(secret), TokenPrefix: row.TokenPrefix,
			Scopes: row.Scopes, CreatedAt: now, ExpiresAt: expiresAt,
		})
	})
	if err != nil {
		return dbq.ApiTokenListRow{}, "", err
	}
	return row, secret, nil
}

// RevokeAll 撤銷一個人所有仍有效的 API Token，回傳撤銷的筆數。
// 呼叫前要先鎖住使用者（FOR UPDATE），見 auth.HoldUser。
func RevokeAll(ctx context.Context, tx pgx.Tx, userID string, now int64) (int64, error) {
	return dbq.New(tx).ApiTokenRevokeAll(ctx, dbq.ApiTokenRevokeAllParams{NowMs: now, UserID: userID})
}
