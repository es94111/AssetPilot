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
	"sync"
	"time"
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
		return nil, errors.New("Apple JWK missing modulus/exponent")
	}
	n, err1 := base64.RawURLEncoding.DecodeString(k.N)
	e, err2 := base64.RawURLEncoding.DecodeString(k.E)
	if err1 != nil || err2 != nil || len(e) > 4 {
		return nil, errors.New("Invalid JWK")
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

	mu        sync.Mutex
	keys      []jwk
	fetchedAt time.Time // 上次成功
	triedAt   time.Time // 上次開始連線，不論成功與否
	flight    *flight
}

type flight struct {
	done chan struct{}
	err  error
}

// find 找出 kid 對應的金鑰，找不到時回傳 false。
func (c *jwks) find(ctx context.Context, kid string) (jwk, bool, error) {
	for waited := false; ; waited = true {
		c.mu.Lock()
		now := c.now()
		if !c.fetchedAt.IsZero() && now.Sub(c.fetchedAt) < jwksTTL {
			for _, k := range c.keys {
				if k.KID == kid {
					c.mu.Unlock()
					return k, true, nil
				}
			}
			if waited || now.Sub(c.triedAt) < jwksRefetch {
				c.mu.Unlock()
				return jwk{}, false, nil
			}
		}
		f, mine := c.flight, false
		if f == nil {
			f, mine = &flight{done: make(chan struct{}), err: errFetch}, true
			c.flight, c.triedAt = f, now
		}
		c.mu.Unlock()
		if mine {
			// 其他請求也在等這次的結果，發起的人離開時不能中斷。
			c.refresh(context.WithoutCancel(ctx), f)
		}
		select {
		case <-f.done:
		case <-ctx.Done():
			return jwk{}, false, ctx.Err()
		}
		if f.err != nil {
			return jwk{}, false, f.err
		}
	}
}

func (c *jwks) refresh(ctx context.Context, f *flight) {
	var keys []jwk
	defer func() { // 發生 panic 時也要放行等待的請求
		c.mu.Lock()
		if f.err == nil {
			c.keys, c.fetchedAt = keys, c.now()
		}
		c.flight = nil
		c.mu.Unlock()
		close(f.done)
	}()
	keys, f.err = c.fetch(ctx)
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
		return nil, fmt.Errorf("Apple JWKS fetch failed: %d", status)
	}
	var reply struct {
		Keys []jwk `json:"keys"`
	}
	if json.Unmarshal(body, &reply) != nil {
		return nil, errReply
	}
	return reply.Keys, nil
}
