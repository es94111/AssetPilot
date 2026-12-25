package mcpauth

import (
	"context"
	"crypto"
	"crypto/rand"
	"crypto/rsa"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"math"
	"math/big"
	"regexp"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

const (
	refreshTokenPrefix = "ap_mcp_oauth_refresh_"
	codePrefix         = "ap_mcp_oauth_code_"
	secretPrefix       = "ap_mcp_client_secret_"

	assertionType     = "urn:ietf:params:oauth:client-assertion-type:jwt-bearer"
	assertionMaxBytes = 16 << 10
	assertionSkew     = time.Minute
	assertionLifetime = 10 * time.Minute
	auditRetention    = 30 * 24 * time.Hour
)

// opaque 產生 256 位元的隨機憑證。
func opaque(prefix string) string {
	var b [32]byte
	rand.Read(b[:])
	return prefix + base64.RawURLEncoding.EncodeToString(b[:])
}

// 32 個位元組編碼後是 43 個字，最後一個字的末兩個位元一定是 0。
var opaqueValue = regexp.MustCompile(`^[A-Za-z0-9_-]{42}[AEIMQUYcgkosw048]$`)

// isOpaque 對應 hasOpaqueValueFormat，不是本站核發的格式就不必查資料庫。
func isOpaque(value, prefix string) bool {
	rest, ok := strings.CutPrefix(value, prefix)
	return ok && opaqueValue.MatchString(rest)
}

// digest 是存進資料庫的內容。原文是 256 位元的亂數，猜不出來，不需要慢速雜湊。
func digest(value string) string {
	sum := sha256.Sum256([]byte(value))
	return hex.EncodeToString(sum[:])
}

type authSource int

const (
	sourceNone authSource = iota
	sourceBasic
	sourcePost
	sourceAssertion
)

// clientCredentials 對應 McpOAuthClientCredentials。
type clientCredentials struct {
	clientID      string
	source        authSource
	secret        string
	assertionType string
	assertion     string
}

var basicHeader = regexp.MustCompile(`(?i)^Basic[ \t]+([^ \t]+)$`)

// parseCredentials 對應 parseMcpOAuthClientCredentials。form 的欄位沒有送或空白時都是空字串。
func parseCredentials(header string, form clientCredentials) (clientCredentials, error) {
	header = textx.Trim(header)
	asserted := form.assertionType != "" || form.assertion != ""
	if header == "" {
		if form.clientID == "" {
			return form, fail("invalid_request", "client_id is required")
		}
		switch {
		case asserted:
			if form.secret != "" || form.assertionType == "" || form.assertion == "" {
				return form, denied("Invalid client assertion credentials")
			}
			form.source = sourceAssertion
		case form.secret != "":
			form.source = sourcePost
		default:
			form.source = sourceNone
		}
		return form, nil
	}
	m := basicHeader.FindStringSubmatch(header)
	if m == nil {
		return form, denied("Unsupported client authentication method")
	}
	if asserted {
		return form, denied("Conflicting client authentication methods")
	}
	id, secret, found := strings.Cut(strings.ToValidUTF8(string(decodeBase64(m[1])), "\uFFFD"), ":")
	if !found || id == "" {
		return form, denied("Invalid HTTP Basic client credentials")
	}
	if secret == "" || (form.clientID != "" && form.clientID != id) || form.secret != "" {
		return form, denied("Invalid or conflicting client credentials")
	}
	return clientCredentials{clientID: id, source: sourceBasic, secret: secret}, nil
}

// decodeBase64 對應 Buffer.from(s, "base64")：兩種字母表都接受，略過看不懂的字元，遇到 = 就結束。
func decodeBase64(s string) []byte {
	s, _, _ = strings.Cut(s, "=")
	s = strings.Map(func(r rune) rune {
		switch {
		case r == '+':
			return '-'
		case r == '/':
			return '_'
		case r >= 'A' && r <= 'Z', r >= 'a' && r <= 'z', r >= '0' && r <= '9', r == '-', r == '_':
			return r
		}
		return -1
	}, s)
	if len(s)%4 == 1 { // 剩一個字湊不成一個位元組
		s = s[:len(s)-1]
	}
	b, _ := base64.RawURLEncoding.DecodeString(s) // 已經只剩合法字元
	return b
}

// authenticate 對應 verifyMcpOAuthClientAuthentication。audience 是收到請求的端點網址。
func (s *Service) authenticate(ctx context.Context, c *Client, cred clientCredentials, audience string) (bool, error) {
	if cred.clientID != c.ID {
		return false, nil
	}
	switch cred.source {
	case sourceNone:
		return c.AuthMethod == authNone, nil
	case sourceAssertion:
		if c.AuthMethod != authPrivateKey || c.SigningAlg != "RS256" || cred.assertionType != assertionType {
			return false, nil
		}
		claims, err := s.checkAssertion(ctx, c, cred.assertion, audience, false)
		if errors.Is(err, errKeyNotFound) { // 對方可能剛換過金鑰，重新抓一次
			claims, err = s.checkAssertion(ctx, c, cred.assertion, audience, true)
		}
		if err != nil {
			return false, err
		}
		return s.consumeAssertion(ctx, c.ID, claims)
	}
	// 保留 Basic 與 POST 互通的相容性。要求簽章的用戶端不能改用舊密鑰。
	if c.AuthMethod == authPrivateKey || c.secretExpiresAt != 0 && c.secretExpiresAt <= s.d.NowMS() {
		return false, nil
	}
	return checkSecret(c.secretHash, cred.secret), nil
}

func (s *Service) checkAssertion(ctx context.Context, c *Client, assertion, audience string, refresh bool) (assertionClaims, error) {
	keys, err := s.clientKeys(ctx, c, refresh)
	if err != nil {
		return assertionClaims{}, err
	}
	return verifyAssertion(assertion, c.ID, audience, keys, s.d.Now())
}

// checkSecret 對應 verifyIssuedClientSecret。
func checkSecret(expectedHash, presented string) bool {
	expected, err := hex.DecodeString(expectedHash)
	if err != nil || len(expected) != sha256.Size || !isOpaque(presented, secretPrefix) {
		return false
	}
	actual := sha256.Sum256([]byte(presented))
	return subtle.ConstantTimeCompare(expected, actual[:]) == 1
}

// consumeAssertion 對應 consumeClientAssertion。同一個 jti 只有第一次會寫入成功。
func (s *Service) consumeAssertion(ctx context.Context, clientID string, claims assertionClaims) (used bool, err error) {
	now := s.d.NowMS()
	err = s.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		q := dbq.New(tx)
		if err := q.McpAuthPruneAssertions(ctx, now-auditRetention.Milliseconds()); err != nil {
			return err
		}
		n, err := q.McpAuthInsertAssertion(ctx, dbq.McpAuthInsertAssertionParams{
			ClientID: clientID, Jti: claims.jti, ExpiresAt: claims.expiresAt, CreatedAt: now,
		})
		used = n == 1
		return err
	})
	return used, err
}

type assertionClaims struct {
	jti       string
	expiresAt int64 // 毫秒
}

var (
	base64URL      = regexp.MustCompile(`^[A-Za-z0-9_-]+$`)
	assertionJTI   = regexp.MustCompile(`^[A-Za-z0-9._~-]{16,256}$`)
	errKeyNotFound = denied("Client assertion key was not found")
)

// verifyAssertion 對應 verifyMcpOAuthClientAssertion。只接受 RS256，而且 kid 要對得到公鑰。
func verifyAssertion(assertion, clientID, audience string, jwks []any, at time.Time) (assertionClaims, error) {
	reject := func(message string) (assertionClaims, error) { return assertionClaims{}, denied(message) }
	if len(assertion) > assertionMaxBytes {
		return reject("Client assertion is invalid")
	}
	parts := strings.Split(assertion, ".")
	if len(parts) != 3 {
		return reject("Client assertion is not a JWT")
	}
	header, ok := decodeObject(parts[0])
	if !ok {
		return reject("Client assertion header is not valid")
	}
	payload, ok := decodeObject(parts[1])
	if !ok {
		return reject("Client assertion payload is not valid")
	}
	kid, _ := header["kid"].(string)
	if header["alg"] != "RS256" || kid == "" {
		return reject("Client assertion must use RS256 and include kid")
	}
	key, err := signingKey(jwks, kid)
	if err != nil {
		return assertionClaims{}, err
	}
	signed := sha256.Sum256([]byte(parts[0] + "." + parts[1]))
	if !base64URL.MatchString(parts[2]) || rsa.VerifyPKCS1v15(key, crypto.SHA256, signed[:], decodeBase64(parts[2])) != nil {
		return reject("Client assertion signature is invalid")
	}

	now, skew, lifetime := float64(at.UnixMilli()), float64(assertionSkew.Milliseconds()), float64(assertionLifetime.Milliseconds())
	if payload["iss"] != any(clientID) || payload["sub"] != any(clientID) || !hasAudience(payload["aud"], audience) {
		return reject("Client assertion claims do not match this client or token endpoint")
	}
	exp, ok := payload["exp"].(float64)
	if !ok || exp*1000 <= now-skew {
		return reject("Client assertion is expired")
	}
	if exp*1000 > now+lifetime {
		return reject("Client assertion lifetime is too long")
	}
	if v := payload["iat"]; v != nil {
		if iat, ok := v.(float64); !ok || iat*1000 > now+skew || iat*1000 < now-lifetime {
			return reject("Client assertion issued-at claim is invalid")
		}
	}
	if v := payload["nbf"]; v != nil {
		if nbf, ok := v.(float64); !ok || nbf*1000 > now+skew {
			return reject("Client assertion is not active yet")
		}
	}
	jti, _ := payload["jti"].(string)
	if !assertionJTI.MatchString(jti) {
		return reject("Client assertion must include a unique jti")
	}
	return assertionClaims{jti, int64(math.Round(exp * 1000))}, nil
}

func decodeObject(segment string) (map[string]any, bool) {
	var out map[string]any
	if !base64URL.MatchString(segment) || json.Unmarshal(decodeBase64(segment), &out) != nil {
		return nil, false
	}
	return out, out != nil
}

func hasAudience(v any, expected string) bool {
	if list, ok := v.([]any); ok {
		for _, item := range list {
			if item == any(expected) {
				return true
			}
		}
		return false
	}
	return v == any(expected)
}

// signingKey 對應 getClientAssertionJwk，再加上金鑰強度檢查。
func signingKey(jwks []any, kid string) (*rsa.PublicKey, error) {
	var jwk map[string]any
	for _, candidate := range jwks {
		if key, ok := candidate.(map[string]any); ok && truthyString(key["kid"]) == kid {
			jwk = key
			break
		}
	}
	if jwk == nil {
		return nil, errKeyNotFound
	}
	allowed := func(name, want string) bool { v := jwk[name]; return v == nil || v == any(want) }
	if jwk["kty"] != "RSA" || !allowed("use", "sig") || !allowed("alg", "RS256") {
		return nil, denied("Client assertion key is not an RSA signing key")
	}
	n, okN := jwk["n"].(string)
	e, okE := jwk["e"].(string)
	exponent := new(big.Int).SetBytes(decodeBase64(e))
	if !okN || !okE || !exponent.IsInt64() || exponent.Int64() > math.MaxInt32 {
		return nil, denied("Client assertion key could not be parsed")
	}
	key := &rsa.PublicKey{N: new(big.Int).SetBytes(decodeBase64(n)), E: int(exponent.Int64())}
	if key.N.BitLen() < 2048 {
		return nil, denied("Client assertion RSA key is too weak")
	}
	return key, nil
}

// truthyString 對應 String(v || "")。
func truthyString(v any) string {
	if v == nil || v == false || v == 0.0 {
		return ""
	}
	return jsString(v)
}
