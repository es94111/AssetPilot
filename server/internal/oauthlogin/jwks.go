package oauthlogin

import (
	"context"
	"crypto/rsa"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"math/big"
	"net/http"
	"slices"
	"sync"
	"time"

	"github.com/es94111/AssetPilot/server/internal/upstream"
)

const (
	appleKeysURL = "https://appleid.apple.com/auth/keys"
	jwksTTL      = time.Hour
	// 遇到沒看過的 kid 時，最快多久可以重抓一次。沒有限制的話，
	// 別人可以用假的 kid 讓伺服器一直對外連線。
	jwksRefetch = time.Minute
)

type jwk struct {
	KID string `json:"kid"`
	N   string `json:"n"`
	E   string `json:"e"`
}

func (k jwk) publicKey() (*rsa.PublicKey, error) {
	if k.N == "" || k.E == "" {
		return nil, invalidToken("Apple JWK missing modulus/exponent")
	}
	n, err1 := base64.RawURLEncoding.DecodeString(k.N)
	e, err2 := base64.RawURLEncoding.DecodeString(k.E)
	if err1 != nil || err2 != nil || len(e) > 4 {
		return nil, invalidToken("Invalid JWK")
	}
	return &rsa.PublicKey{N: new(big.Int).SetBytes(n), E: int(new(big.Int).SetBytes(e).Int64())}, nil
}

// jwks 快取 Apple 的公開金鑰，對應 fetchAppleJwks。
//
// Node 只在一小時到期後重抓，Apple 換金鑰時最多有一小時無法登入。
// 這裡遇到沒看過的 kid 會提早重抓。同時需要重抓的請求共用一次連線。
type jwks struct {
	now   func() time.Time
	fetch func(context.Context) ([]jwk, error)
	once  upstream.Once[struct{}]

	mu        sync.Mutex
	keys      []jwk
	fetchedAt time.Time // 上次成功
	triedAt   time.Time // 上次開始連線，不論成功與否
}

// find 找出 kid 對應的金鑰，找不到時回傳 false。
func (c *jwks) find(ctx context.Context, kid string) (jwk, bool, error) {
	key, found, stale := c.lookup(kid)
	if found || !stale {
		return key, found, nil
	}
	_, err := c.once.Do(ctx, "", func(ctx context.Context) (struct{}, error) {
		// 上一次連線可能剛好在查詢之後完成，再看一次才不會重複連線。
		if _, found, stale := c.lookup(kid); found || !stale {
			return struct{}{}, nil
		}
		return struct{}{}, c.refresh(ctx)
	})
	if err != nil {
		return jwk{}, false, err
	}
	key, found, _ = c.lookup(kid)
	return key, found, nil
}

// lookup 只看快取。stale 為 true 時才可以重抓。
func (c *jwks) lookup(kid string) (key jwk, found, stale bool) {
	c.mu.Lock()
	defer c.mu.Unlock()
	now := c.now()
	if c.fetchedAt.IsZero() || now.Sub(c.fetchedAt) >= jwksTTL {
		return jwk{}, false, true
	}
	if i := slices.IndexFunc(c.keys, func(k jwk) bool { return k.KID == kid }); i >= 0 {
		return c.keys[i], true, false
	}
	return jwk{}, false, now.Sub(c.triedAt) >= jwksRefetch
}

func (c *jwks) refresh(ctx context.Context) error {
	c.mu.Lock()
	c.triedAt = c.now()
	c.mu.Unlock()
	keys, err := c.fetch(ctx)
	if err != nil {
		return err
	}
	c.mu.Lock()
	defer c.mu.Unlock()
	c.keys, c.fetchedAt = keys, c.now()
	return nil
}

func (s *Service) fetchAppleKeys(ctx context.Context) ([]jwk, error) {
	endpoint := s.d.Env.Get("APPLE_JWKS_URL")
	if endpoint == "" {
		endpoint = appleKeysURL
	}
	req, err := http.NewRequest(http.MethodGet, endpoint, nil)
	if err != nil {
		return nil, errors.New("APPLE_JWKS_URL 不是正確的網址")
	}
	status, body, err := s.call(ctx, req)
	if err != nil {
		return nil, err
	}
	if !succeeded(status) {
		return nil, invalidToken(fmt.Sprintf("Apple JWKS fetch failed: %d", status))
	}
	var reply struct {
		Keys []jwk `json:"keys"`
	}
	if json.Unmarshal(body, &reply) != nil {
		return nil, errReply
	}
	return reply.Keys, nil
}
