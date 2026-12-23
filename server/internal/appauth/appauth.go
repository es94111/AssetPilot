// Package appauth 處理手機 App 專用的登入流程：App 登入票券，以及 Google Play 的
// 完整性檢查（Play Integrity）。
//
// Google 與 Apple 登入檢查完整性時，順序要和 Node 相同：
//
//	integrity := appauth.From(d)
//	if token != "" && integrity.Configured() {
//		check := appauth.IntegrityCheck{Token: token, Context: "google", Request: r}
//		if integrity.ConsumeNonce(nonce) {
//			check.ExpectedNonce = nonce
//		}
//		if !integrity.Verify(r.Context(), check).OK && integrity.Enforced() {
//			return nil, httpapi.Reject(http.StatusForbidden, "裝置完整性驗證未通過，請於 Google Play 安裝的官方 App 重試")
//		}
//	}
package appauth

import (
	"crypto/rand"
	"encoding/base64"
	"time"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
)

const (
	ticketTTL = 2 * time.Minute
	nonceTTL  = 10 * time.Minute
	// 正常使用不會同時有這麼多筆。滿了會先移除最舊的。
	maxPending = 10_000
)

// Service 保管還沒用掉的票券與一次性代碼，以及 Google 的存取權杖。整個程式共用一份。
type Service struct {
	d       *core.Deps
	tickets *httpapi.TTLMap[string, ticket]
	nonces  *httpapi.TTLMap[string, struct{}]
	google  googleClient
}

// From 取得共用的 Service。發出和兌換一定要用同一份，不要自己建立。
func From(d *core.Deps) *Service { return core.Shared(d, build) }

func build(d *core.Deps) *Service {
	return &Service{
		d:       d,
		tickets: httpapi.NewTTLMap[string, ticket](ticketTTL, maxPending, d.Now),
		nonces:  httpapi.NewTTLMap[string, struct{}](nonceTTL, maxPending, d.Now),
	}
}

// randomToken 對應 crypto.randomBytes(size).toString('base64url')。
func randomToken(size int) string {
	b := make([]byte, size)
	_, _ = rand.Read(b) // 標準庫保證不會回傳錯誤，取不到亂數時程式直接中止
	return base64.RawURLEncoding.EncodeToString(b)
}
