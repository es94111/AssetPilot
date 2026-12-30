// Package appleauth handles Apple's token exchange, identity-token verification and token revocation.
package appleauth

import (
	"context"
	"crypto/rsa"
	"encoding/base64"
	"encoding/json"
	"errors"
	"io"
	"math/big"
	"net/http"
	"net/url"
	"strings"
	"sync"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/golang-jwt/jwt/v5"
)

const (
	Issuer         = "https://appleid.apple.com"
	keyTTL         = time.Hour
	requestTimeout = 10 * time.Second
	responseLimit  = 1 << 20
)

var ErrProvider = errors.New("暫時無法透過 Apple 身分服務完成操作")

type Service struct {
	d         *core.Deps
	mu        sync.Mutex
	keys      map[string]*rsa.PublicKey
	keysUntil time.Time
}

func From(d *core.Deps) *Service {
	return core.Shared(d, func(d *core.Deps) *Service { return &Service{d: d} })
}

type Claims struct {
	jwt.RegisteredClaims
	Nonce         string `json:"nonce"`
	CodeHash      string `json:"c_hash"`
	Email         string `json:"email"`
	EmailVerified any    `json:"email_verified"`
}

func (c Claims) VerifiedEmail() bool {
	return c.EmailVerified == true || c.EmailVerified == "true"
}

type Tokens struct {
	IdentityToken string `json:"id_token"`
	RefreshToken  string `json:"refresh_token"`
}

func (s *Service) Verify(ctx context.Context, raw, clientID string) (Claims, error) {
	claims := Claims{}
	if len(raw) == 0 || len(raw) > 16384 || clientID == "" {
		return claims, ErrProvider
	}
	_, err := jwt.ParseWithClaims(raw, &claims, func(token *jwt.Token) (any, error) {
		kid, _ := token.Header["kid"].(string)
		if kid == "" || len(kid) > 128 {
			return nil, ErrProvider
		}
		return s.publicKey(ctx, kid)
	}, jwt.WithValidMethods([]string{"RS256"}), jwt.WithIssuer(Issuer),
		jwt.WithAudience(clientID), jwt.WithExpirationRequired(), jwt.WithTimeFunc(s.d.Now),
		jwt.WithIssuedAt(), jwt.WithLeeway(time.Minute))
	if err != nil || claims.Subject == "" || len(claims.Subject) > 255 || claims.IssuedAt == nil || len(claims.Audience) != 1 {
		return Claims{}, ErrProvider
	}
	return claims, nil
}

func (s *Service) Exchange(ctx context.Context, code, clientID, redirect string) (Tokens, error) {
	if code == "" || len(code) > 4096 {
		return Tokens{}, ErrProvider
	}
	form := url.Values{"code": {code}, "grant_type": {"authorization_code"}}
	if redirect != "" {
		form.Set("redirect_uri", redirect)
	}
	var tokens Tokens
	if err := s.clientRequest(ctx, "/auth/token", clientID, form, &tokens); err != nil {
		return Tokens{}, err
	}
	if tokens.IdentityToken == "" || tokens.RefreshToken == "" || len(tokens.RefreshToken) > 16384 {
		return Tokens{}, ErrProvider
	}
	return tokens, nil
}

func (s *Service) Revoke(ctx context.Context, clientID, refreshToken string) error {
	form := url.Values{"token": {refreshToken}, "token_type_hint": {"refresh_token"}}
	return s.clientRequest(ctx, "/auth/revoke", clientID, form, nil)
}

func (s *Service) clientRequest(ctx context.Context, path, clientID string, form url.Values, out any) error {
	configured := config.AppleLogin(s.d.Env)
	if clientID == "" || clientID != configured.NativeID && clientID != configured.WebID {
		return ErrProvider
	}
	key, err := configured.SigningKey()
	if err != nil {
		return ErrProvider
	}
	now := s.d.Now()
	secret := jwt.NewWithClaims(jwt.SigningMethodES256, jwt.RegisteredClaims{
		Issuer: configured.TeamID, Subject: clientID, Audience: jwt.ClaimStrings{Issuer},
		IssuedAt: jwt.NewNumericDate(now), ExpiresAt: jwt.NewNumericDate(now.Add(5 * time.Minute)),
	})
	secret.Header["kid"] = configured.KeyID
	signed, err := secret.SignedString(key)
	if err != nil {
		return ErrProvider
	}
	form.Set("client_id", clientID)
	form.Set("client_secret", signed)
	return s.request(ctx, path, form.Encode(), out)
}

func (s *Service) request(ctx context.Context, path, body string, out any) error {
	ctx, cancel := context.WithTimeout(ctx, requestTimeout)
	defer cancel()
	method := http.MethodGet
	if body != "" {
		method = http.MethodPost
	}
	req, err := http.NewRequestWithContext(ctx, method, Issuer+path, strings.NewReader(body))
	if err != nil {
		return ErrProvider
	}
	if method == http.MethodPost {
		req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	}
	client := *s.d.HTTP
	client.CheckRedirect = func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }
	resp, err := client.Do(req)
	if err != nil {
		return ErrProvider
	}
	defer func() { _ = resp.Body.Close() }()
	if resp.StatusCode != http.StatusOK {
		return ErrProvider
	}
	if out == nil {
		return nil
	}
	data, err := io.ReadAll(io.LimitReader(resp.Body, responseLimit+1))
	if err != nil || len(data) > responseLimit || json.Unmarshal(data, out) != nil {
		return ErrProvider
	}
	return nil
}

func (s *Service) publicKey(ctx context.Context, kid string) (*rsa.PublicKey, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.d.Now().Before(s.keysUntil) {
		if key := s.keys[kid]; key != nil {
			return key, nil
		}
		// Apple 會輪替 key；短時間內的未知 kid 不得觸發每次重抓。
		if s.d.Now().Before(s.keysUntil.Add(-keyTTL + time.Minute)) {
			return nil, ErrProvider
		}
	}
	var jwks struct {
		Keys []struct{ Kty, Use, Alg, Kid, N, E string }
	}
	if err := s.request(ctx, "/auth/keys", "", &jwks); err != nil {
		return nil, err
	}
	keys := map[string]*rsa.PublicKey{}
	for _, j := range jwks.Keys {
		if j.Kty != "RSA" || j.Use != "sig" || j.Alg != "RS256" || j.Kid == "" {
			continue
		}
		nRaw, nErr := base64.RawURLEncoding.DecodeString(j.N)
		eRaw, eErr := base64.RawURLEncoding.DecodeString(j.E)
		if nErr != nil || eErr != nil || len(nRaw) > 1024 || len(eRaw) > 4 {
			continue
		}
		n := new(big.Int).SetBytes(nRaw)
		e := new(big.Int).SetBytes(eRaw).Int64()
		if n.BitLen() >= 2048 && e >= 3 && e <= 1<<31-1 && e%2 == 1 {
			keys[j.Kid] = &rsa.PublicKey{N: n, E: int(e)}
		}
	}
	s.keys, s.keysUntil = keys, s.d.Now().Add(keyTTL)
	if key := keys[kid]; key != nil {
		return key, nil
	}
	return nil, ErrProvider
}
