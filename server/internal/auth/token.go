package auth

import (
	"context"
	"errors"
	"fmt"

	"github.com/golang-jwt/jwt/v5"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/keyring"
)

// VerifyToken 對應 verifyToken：只檢查 JWT，不檢查使用者和登入紀錄。
func (s *Service) VerifyToken(ctx context.Context, token string) (*Claims, error) {
	return verify(ringKeys{ctx, s}, token, s.Now())
}

// VerifyTokenAnyAge 對應 verifyToken(token, { ignoreExpiration: true })。
// 只給登出使用：過期的登入仍要能撤銷它自己的登入紀錄。
func (s *Service) VerifyTokenAnyAge(ctx context.Context, token string) (*Claims, error) {
	return verify(ringKeys{ctx, s}, token, s.Now(), jwt.WithoutClaimsValidation())
}

// ringKeys 讓 Verify 使用金鑰環，選擇規則照 lib/auth.ts 的 verifyToken。
type ringKeys struct {
	ctx context.Context
	s   *Service
}

func (ringKeys) Active() (string, []byte, bool) { return "", nil, false } // 只用來驗證，不簽發

// keyError 代表查金鑰的過程出錯，例如資料庫逾時。這和憑證無效不同，不能把人登出。
type keyError struct{ error }

func (e keyError) Unwrap() error { return e.error }

func (k ringKeys) ByID(kid string) ([]byte, error) {
	key, err := k.s.Keys.ByID(k.ctx, keyring.PurposeJWT, kid)
	if err != nil && !errors.Is(err, keyring.ErrUnknownKey) {
		return nil, keyError{err}
	}
	return key.Secret, err
}

// Legacy 是沒有 kid 的舊憑證所用的金鑰。金鑰環啟用後改用環裡標記的那一把，不再相信 JWT_SECRET。
func (k ringKeys) Legacy() ([]byte, error) {
	enabled, err := k.s.Keys.Enabled(k.ctx)
	if err != nil {
		return nil, keyError{err}
	}
	if !enabled {
		return []byte(k.s.Env.Get("JWT_SECRET")), nil
	}
	keys, err := k.s.Keys.Legacy(k.ctx, keyring.PurposeJWT)
	if err != nil {
		return nil, keyError{err}
	}
	if len(keys) != 1 {
		return nil, fmt.Errorf("舊憑證的金鑰應有一把，現在有 %d 把", len(keys))
	}
	return keys[0].Secret, nil
}

// signingKey 是已經取得的簽發金鑰。kid 是空字串代表金鑰環沒有啟用。
type signingKey struct {
	kid    string
	secret []byte
}

func (k signingKey) Active() (string, []byte, bool) { return k.kid, k.secret, k.kid != "" }
func (k signingKey) Legacy() ([]byte, error)        { return k.secret, nil }
func (signingKey) ByID(string) ([]byte, error)      { return nil, errors.New("只用來簽發") }

// Signer 對應 signToken，已經取得金鑰，可以在資料庫交易裡使用。
type Signer struct {
	s   *Service
	key signingKey
}

// Signer 取得目前的簽發金鑰。金鑰環會查資料庫，所以要在開始交易之前呼叫。
func (s *Service) Signer(ctx context.Context) (*Signer, error) {
	key, ok, err := s.Keys.Active(ctx, keyring.PurposeJWT)
	if err != nil {
		return nil, fmt.Errorf("取得 JWT 簽發金鑰: %w", err)
	}
	if !ok {
		return &Signer{s, signingKey{secret: []byte(s.Env.Get("JWT_SECRET"))}}, nil
	}
	if key.KID == "" {
		return nil, errors.New("JWT 簽發金鑰沒有識別碼")
	}
	return &Signer{s, signingKey{key.KID, key.Secret}}, nil
}

// sign 簽發登入憑證。App 存在裝置的加密空間，效期比瀏覽器長。
func (g *Signer) sign(userID string, tokenVersion int64, sessionID string, app bool) (string, error) {
	name, value := "JWT_EXPIRES", "7d"
	if app {
		name, value = "APP_JWT_EXPIRES", "90d"
	}
	if v := g.s.Env.Get(name); v != "" {
		value = v
	}
	ttl, err := config.ParseJSDuration(value)
	if err != nil {
		return "", fmt.Errorf("%s 設定錯誤: %w", name, err)
	}
	return Sign(g.key, Claims{UserID: userID, TokenVersion: tokenVersion, SessionID: sessionID}, ttl, g.s.Now())
}

// tokenExpiresAt 對應 getTokenExpiresAt，單位是毫秒。只讀內容，不驗證簽章。
func tokenExpiresAt(token string) int64 {
	c := new(Claims)
	if _, _, err := jwt.NewParser().ParseUnverified(token, c); err != nil || c.ExpiresAt == nil {
		return 0
	}
	return c.ExpiresAt.UnixMilli()
}
