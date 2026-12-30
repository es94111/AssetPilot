package config

import (
	"crypto/ecdsa"
	"encoding/hex"
	"errors"
	"net/url"
	"strings"

	"github.com/golang-jwt/jwt/v5"
)

// AppleSignIn 保留原生 App ID 與網站的 Services ID。Apple 的身分令牌不能跨 audience 使用。
type AppleSignIn struct {
	NativeID           string
	WebID              string
	RedirectURI        string
	TeamID             string
	KeyID              string
	PrivateKey         string
	GrantEncryptionKey string
}

func AppleLogin(e Env) AppleSignIn {
	return AppleSignIn{
		NativeID:           strings.TrimSpace(e.Get("APPLE_CLIENT_ID")),
		WebID:              strings.TrimSpace(e.Get("APPLE_WEB_CLIENT_ID")),
		RedirectURI:        strings.TrimSpace(e.Get("APPLE_WEB_REDIRECT_URI")),
		TeamID:             strings.TrimSpace(e.Get("APPLE_TEAM_ID")),
		KeyID:              strings.TrimSpace(e.Get("APPLE_KEY_ID")),
		PrivateKey:         strings.TrimSpace(e.Get("APPLE_PRIVATE_KEY")),
		GrantEncryptionKey: strings.TrimSpace(e.Get("APPLE_GRANT_ENCRYPTION_KEY")),
	}
}

func (c AppleSignIn) NativeEnabled() bool {
	return c.NativeID != "" && c.configured()
}

func (c AppleSignIn) WebEnabled() bool {
	u, err := url.Parse(c.RedirectURI)
	return c.WebID != "" && c.configured() && err == nil && u.Scheme == "https" &&
		u.Hostname() != "" && u.User == nil && u.Path == "/api/auth/apple/callback" &&
		u.RawPath == "" && u.RawQuery == "" && !u.ForceQuery && u.Fragment == ""
}

func (c AppleSignIn) configured() bool {
	key, err := hex.DecodeString(c.GrantEncryptionKey)
	clear(key)
	if c.TeamID == "" || c.KeyID == "" || err != nil || len(key) != 32 {
		return false
	}
	_, err = c.SigningKey()
	return err == nil
}

// SigningKey 驗證 Apple 要求的 P-256 私鑰格式。接受環境變數中轉義的換行。
func (c AppleSignIn) SigningKey() (*ecdsa.PrivateKey, error) {
	key, err := jwt.ParseECPrivateKeyFromPEM([]byte(strings.ReplaceAll(c.PrivateKey, "\\n", "\n")))
	if err != nil || key.Curve.Params().BitSize != 256 {
		return nil, errors.New("用於 Apple 登入的簽章私鑰格式不正確")
	}
	return key, nil
}
