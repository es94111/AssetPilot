package oauthlogin

import (
	"context"
	"crypto"
	"crypto/rsa"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"errors"
	"net/http"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/store"
)

const (
	appleIssuer      = "https://appleid.apple.com"
	appleMaxAgeMS    = 10 * 60 * 1000
	appleClockSkewMS = 60_000
)

// appleClaims 是驗證通過的身分。email 只在 Apple 保證已驗證時才有值。
type appleClaims struct{ sub, email, name string }

// invalidToken 是身分令牌不通過的原因，文字會顯示給使用者，與 Node 相同。
type invalidToken string

func (e invalidToken) Error() string { return string(e) }

// decodePart 解開令牌的一段。JSON 不是物件時回傳 nil，由後面的欄位檢查拒絕。
func decodePart(part string) (map[string]any, bool) {
	raw, err := base64.RawURLEncoding.DecodeString(part)
	var v any
	if err != nil || json.Unmarshal(raw, &v) != nil {
		return nil, false
	}
	m, _ := v.(map[string]any)
	return m, true
}

// verifyApple 對應 verifyAppleIdentityToken，檢查演算法、簽章、iss、aud、時效與 nonce。
// 會對外取得公開金鑰，不可在資料庫交易裡呼叫。
func (s *Service) verifyApple(ctx context.Context, token any, nonce string) (appleClaims, error) {
	clientID := s.d.Env.Get("APPLE_CLIENT_ID")
	if clientID == "" {
		return appleClaims{}, invalidToken("Apple 登入未設定（缺少 APPLE_CLIENT_ID）")
	}
	text, _ := token.(string)
	parts := strings.Split(text, ".")
	if len(parts) != 3 {
		return appleClaims{}, invalidToken("Apple 身分令牌格式錯誤")
	}
	header, ok1 := decodePart(parts[0])
	claims, ok2 := decodePart(parts[1])
	if !ok1 || !ok2 {
		return appleClaims{}, invalidToken("Apple 身分令牌內容無法解析")
	}
	// 只接受 RS256，避免 alg=none，或把公開金鑰當成 HMAC 金鑰來偽造。
	if alg := jsin.String(header["alg"]); alg != "RS256" {
		if alg == "" {
			alg = "unknown"
		}
		return appleClaims{}, invalidToken("不支援的 Apple 簽章演算法：" + alg)
	}
	kid := jsin.String(header["kid"])
	if kid == "" {
		return appleClaims{}, invalidToken("Apple 身分令牌缺少 kid")
	}
	key, found, err := s.keys.find(ctx, kid)
	if err != nil {
		return appleClaims{}, invalidToken("無法取得 Apple 公開金鑰：" + err.Error())
	}
	if !found {
		return appleClaims{}, invalidToken("找不到對應的 Apple 簽署金鑰")
	}
	public, err := key.publicKey()
	if err != nil {
		return appleClaims{}, invalidToken("Apple 身分令牌簽章驗證失敗：" + err.Error())
	}
	signature, err := base64.RawURLEncoding.DecodeString(parts[2])
	sum := sha256.Sum256([]byte(parts[0] + "." + parts[1]))
	if err != nil || rsa.VerifyPKCS1v15(public, crypto.SHA256, sum[:], signature) != nil {
		return appleClaims{}, invalidToken("Apple 身分令牌簽章無效")
	}
	return checkApple(claims, clientID, nonce, s.d.Now())
}

// checkApple 檢查簽章已經通過的內容。
func checkApple(claims map[string]any, clientID, nonce string, at time.Time) (appleClaims, error) {
	now := float64(at.UnixMilli())
	aud := claims["aud"]
	if list, ok := aud.([]any); ok {
		aud = nil
		if len(list) > 0 {
			aud = list[0]
		}
	}
	exp, hasExp := claims["exp"].(float64)
	iat, hasIat := claims["iat"].(float64)
	sub := jsin.String(claims["sub"])
	switch {
	case claims["iss"] != appleIssuer:
		return appleClaims{}, invalidToken("Apple 身分令牌簽發者無效")
	case aud != clientID:
		return appleClaims{}, invalidToken("Apple 身分令牌受眾與本 App 不符")
	case !hasExp || exp*1000 <= now:
		return appleClaims{}, invalidToken("Apple 身分令牌已過期")
	case hasIat && iat*1000 > now+appleClockSkewMS:
		return appleClaims{}, invalidToken("Apple 身分令牌簽發時間無效")
	case hasIat && now-iat*1000 > appleMaxAgeMS:
		return appleClaims{}, invalidToken("Apple 身分令牌已過期")
	case nonce == "" || claims["nonce"] != nonce:
		return appleClaims{}, invalidToken("Apple 身分令牌 nonce 不符")
	case sub == "":
		return appleClaims{}, invalidToken("Apple 身分令牌缺少使用者識別碼")
	}
	return appleClaims{sub, appleEmail(claims), jsin.Trim(jsin.String(claims["name"]))}, nil
}

// appleEmail 對應同名函式，只回傳 Apple 保證已驗證的信箱。
func appleEmail(claims map[string]any) string {
	flag := claims["email_verified"]
	if flag == nil {
		flag = claims["emailVerified"]
	}
	if !verified(flag) {
		return ""
	}
	return auth.NormalizeEmail(jsin.String(claims["email"]))
}

// verified 讀取供應商的驗證旗標，有的端點送布林值，有的送文字。
func verified(flag any) bool { return strings.ToLower(jsin.String(flag)) == "true" }

func (s *Service) appleLogin(r *http.Request) (*httpapi.Response, error) {
	body := jsin.Read(r.Body, maxBody)
	if !jsin.Truthy(body["identityToken"]) {
		return nil, httpapi.Reject(http.StatusBadRequest, "invalid_identity_token")
	}
	entry, ok := s.apple.take(body["state"])
	if !ok {
		return nil, httpapi.Reject(http.StatusBadRequest, "state_mismatch")
	}
	if !entry.boundTo(jsin.String(body["bindingToken"])) {
		return nil, s.fail(r, "apple", "", "binding_mismatch", httpapi.Reject(http.StatusBadRequest, "state_mismatch"))
	}
	if reason := s.turnstile.Verify(r.Context(), turnstileToken(body), s.d.ClientIP(r), "login"); reason != "" {
		return nil, s.fail(r, "apple", "", "turnstile_failed", httpapi.Reject(http.StatusForbidden, reason))
	}
	claims, err := s.verifyApple(r.Context(), body["identityToken"], entry.nonce)
	if err != nil {
		return nil, s.fail(r, "apple", "", "invalid_identity_token", httpapi.Reject(http.StatusUnauthorized, err.Error()))
	}
	// Apple 只在第一次授權時提供姓名，由 App 另外送來。
	if name := jsin.Trim(jsin.String(body["fullName"])); name != "" {
		claims.name = name
	}
	return s.signIn(r, "apple", func(ctx context.Context, tx pgx.Tx) (dbq.User, *refusal, error) {
		return s.appleUser(ctx, tx, claims)
	})
}

// appleUser 找出或建立 Apple 登入的帳號。不會用信箱自動合併，見套件註解。
func (s *Service) appleUser(ctx context.Context, tx pgx.Tx, c appleClaims) (dbq.User, *refusal, error) {
	q := dbq.New(tx)
	if err := store.LockOwner(ctx, tx, "apple-login", c.sub); err != nil {
		return dbq.User{}, nil, err
	}
	user, err := q.OauthloginUserByApple(ctx, c.sub)
	if errors.Is(err, pgx.ErrNoRows) {
		if err := lockRegistration(ctx, tx); err != nil {
			return dbq.User{}, nil, err
		}
		if c.email != "" {
			_, err := q.OauthloginUserByEmail(ctx, c.email)
			if err == nil {
				return dbq.User{}, emailTaken(c.email,
					"此 Email 已存在其他登入方式的帳號。請改用原登入方式，或在 App 內以原帳號身分綁定 Apple 登入。"), nil
			}
			if !errors.Is(err, pgx.ErrNoRows) {
				return dbq.User{}, nil, err
			}
		}
		// 使用者隱藏信箱時 c.email 是空字串，和 Node 一樣會被註冊檢查擋下。
		return s.create(ctx, tx, newUser{email: c.email, name: c.name, appleID: c.sub})
	}
	if err != nil {
		return dbq.User{}, nil, err
	}
	if c.name != "" && defaultName(user) && c.name != user.DisplayName {
		user.DisplayName = c.name
		err = q.AccountSetDisplayName(ctx, dbq.AccountSetDisplayNameParams{DisplayName: c.name, ID: user.ID})
	}
	return user, nil, err
}
