// Package auth 處理登入憑證，與 Node 版互相通用。
package auth

import (
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"time"

	"github.com/golang-jwt/jwt/v5"
)

type Claims struct {
	UserID       string `json:"userId"`
	TokenVersion int64  `json:"tokenVersion"`
	SessionID    string `json:"sessionId,omitempty"`
	jwt.RegisteredClaims
}

// Keys 由 keyring 套件實作。
type Keys interface {
	Active() (kid string, key []byte, ok bool) // 金鑰環啟用時回傳目前金鑰
	ByID(kid string) ([]byte, error)
	Legacy() ([]byte, error) // 沒有 kid 的舊憑證使用的金鑰
}

func Sign(k Keys, c Claims, ttl time.Duration, now time.Time) (string, error) {
	c.IssuedAt = jwt.NewNumericDate(now)
	c.ExpiresAt = jwt.NewNumericDate(now.Add(ttl))
	t := jwt.NewWithClaims(jwt.SigningMethodHS256, c)
	if kid, key, ok := k.Active(); ok {
		t.Header["kid"] = kid
		return t.SignedString(key)
	}
	key, err := k.Legacy()
	if err != nil {
		return "", err
	}
	return t.SignedString(key)
}

func Verify(k Keys, token string, now time.Time) (*Claims, error) {
	c := new(Claims)
	_, err := jwt.ParseWithClaims(token, c, func(t *jwt.Token) (any, error) {
		raw, present := t.Header["kid"]
		if !present {
			return k.Legacy()
		}
		kid, ok := raw.(string)
		if !ok || kid == "" {
			return nil, errors.New("kid 格式錯誤")
		}
		return k.ByID(kid)
	}, jwt.WithValidMethods([]string{"HS256"}), jwt.WithTimeFunc(func() time.Time { return now }))
	if err != nil {
		return nil, err
	}
	return c, nil
}

// HashToken 對應 login_sessions.token_hash。
func HashToken(token string) string {
	sum := sha256.Sum256([]byte(token))
	return hex.EncodeToString(sum[:])
}
