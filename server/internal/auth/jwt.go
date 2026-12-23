// Package auth 處理登入憑證，與 Node 版互相通用。
package auth

import (
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"regexp"
	"time"

	"github.com/golang-jwt/jwt/v5"
)

// Go 的 base64 解碼會略過換行，jsonwebtoken 不會，所以先檢查字元。
var compactToken = regexp.MustCompile(`^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$`)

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

// errNoKey 擋下空金鑰。HMAC 接受長度 0 的金鑰，漏設 JWT_SECRET 時任何人都能偽造憑證。
var errNoKey = errors.New("沒有可用的 JWT 金鑰")

func Sign(k Keys, c Claims, ttl time.Duration, now time.Time) (string, error) {
	c.IssuedAt = jwt.NewNumericDate(now)
	c.ExpiresAt = jwt.NewNumericDate(c.IssuedAt.Add(ttl)) // jsonwebtoken 從取整後的 iat 起算
	t := jwt.NewWithClaims(jwt.SigningMethodHS256, c)
	if kid, key, ok := k.Active(); ok {
		if len(key) == 0 {
			return "", errNoKey
		}
		t.Header["kid"] = kid
		return t.SignedString(key)
	}
	key, err := k.Legacy()
	if err != nil {
		return "", err
	}
	if len(key) == 0 {
		return "", errNoKey
	}
	return t.SignedString(key)
}

func Verify(k Keys, token string, now time.Time) (*Claims, error) {
	return verify(k, token, now)
}

func verify(k Keys, token string, now time.Time, extra ...jwt.ParserOption) (*Claims, error) {
	if !compactToken.MatchString(token) {
		return nil, jwt.ErrTokenMalformed
	}
	c := new(Claims)
	opts := append([]jwt.ParserOption{
		jwt.WithValidMethods([]string{"HS256"}),
		jwt.WithStrictDecoding(), // 簽章最後一碼換成等值的寫法，jsonwebtoken 也會拒絕
		jwt.WithTimeFunc(func() time.Time { return now }),
	}, extra...)
	_, err := jwt.ParseWithClaims(token, c, func(t *jwt.Token) (any, error) {
		raw, present := t.Header["kid"]
		var key []byte
		var err error
		if !present {
			key, err = k.Legacy()
		} else if kid, ok := raw.(string); ok && kid != "" {
			key, err = k.ByID(kid)
		} else {
			err = errors.New("kid 格式錯誤")
		}
		if err == nil && len(key) == 0 {
			err = errNoKey
		}
		return key, err
	}, opts...)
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
