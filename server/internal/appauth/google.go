package appauth

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strings"
	"sync"
	"time"

	"github.com/golang-jwt/jwt/v5"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

const (
	tokenEndpoint  = "https://oauth2.googleapis.com/token"
	integrityScope = "https://www.googleapis.com/auth/playintegrity"
	callTimeout    = 8 * time.Second
	maxReply       = 1 << 20
)

type serviceAccount struct {
	Email string `json:"client_email"`
	Key   string `json:"private_key"`
}

// googleClient 用服務帳號呼叫 Play Integrity API。
//
// 服務帳號、簽章與存取權杖都不寫進紀錄。Google 的錯誤回應可能提到服務帳號，
// 所以只記狀態碼和錯誤代碼。
type googleClient struct {
	once   sync.Once
	parsed *serviceAccount

	mu        sync.Mutex
	token     string
	expiresAt float64 // 秒，與 Node 的 cachedAccessToken 相同
}

// account 對應 getServiceAccount，只在第一次使用時解析，沒有設定或格式不對時回傳 nil。
func (g *googleClient) account(d *core.Deps) *serviceAccount {
	g.once.Do(func() {
		raw := d.Env.Get("PLAY_INTEGRITY_SERVICE_ACCOUNT_JSON")
		if jsin.Trim(raw) == "" {
			return
		}
		var sa serviceAccount
		// 解析錯誤的訊息可能帶有內容，所以只寫固定文字。
		if json.Unmarshal([]byte(raw), &sa) != nil {
			d.Log.Warn("PLAY_INTEGRITY_SERVICE_ACCOUNT_JSON 不是正確的 JSON，略過完整性檢查")
			return
		}
		if sa.Email == "" || sa.Key == "" {
			d.Log.Warn("PLAY_INTEGRITY_SERVICE_ACCOUNT_JSON 缺少 client_email 或 private_key，略過完整性檢查")
			return
		}
		// 從 .env 讀入時，換行常寫成 \n 兩個字元。
		sa.Key = strings.ReplaceAll(sa.Key, `\n`, "\n")
		g.parsed = &sa
	})
	return g.parsed
}

// accessToken 對應 getAccessToken。到期前 60 秒就換新的。
//
// 連線時不持有鎖。Google 沒有回應時，各請求各自等 8 秒，不會排隊越等越久。
func (g *googleClient) accessToken(ctx context.Context, d *core.Deps, sa *serviceAccount) (string, error) {
	now := d.NowMS() / 1000
	g.mu.Lock()
	token, expiresAt := g.token, g.expiresAt
	g.mu.Unlock()
	if token != "" && expiresAt-60 > float64(now) {
		return token, nil
	}
	key, err := jwt.ParseRSAPrivateKeyFromPEM([]byte(sa.Key))
	if err != nil {
		return "", errors.New("服務帳號的 private_key 不是可用的 RSA 私鑰")
	}
	assertion, err := jwt.NewWithClaims(jwt.SigningMethodRS256, jwt.MapClaims{
		"iss": sa.Email, "scope": integrityScope, "aud": tokenEndpoint, "iat": now, "exp": now + 3600,
	}).SignedString(key)
	if err != nil {
		return "", errors.New("無法用服務帳號簽章")
	}
	form := url.Values{"grant_type": {"urn:ietf:params:oauth:grant-type:jwt-bearer"}, "assertion": {assertion}}
	var reply struct {
		AccessToken any `json:"access_token"`
		ExpiresIn   any `json:"expires_in"`
	}
	if err := call(ctx, d, tokenEndpoint, "application/x-www-form-urlencoded", "", []byte(form.Encode()), &reply); err != nil {
		return "", fmt.Errorf("取得存取權杖: %w", err)
	}
	if token = jsin.String(reply.AccessToken); token == "" {
		return "", errors.New("取得存取權杖: 回應沒有 access_token")
	}
	lifetime := 3600.0
	if jsin.Truthy(reply.ExpiresIn) {
		lifetime = jsin.Number(reply.ExpiresIn)
	}
	g.mu.Lock()
	g.token, g.expiresAt = token, float64(now)+lifetime
	g.mu.Unlock()
	return token, nil
}

// decode 對應 decodeIntegrityToken。
func (g *googleClient) decode(ctx context.Context, d *core.Deps, sa *serviceAccount, integrityToken string) (*verdict, error) {
	token, err := g.accessToken(ctx, d, sa)
	if err != nil {
		return nil, err
	}
	body, err := json.Marshal(map[string]string{"integrityToken": integrityToken})
	if err != nil {
		return nil, err
	}
	endpoint := "https://playintegrity.googleapis.com/v1/" + url.PathEscape(packageName(d.Env)) + ":decodeIntegrityToken"
	var reply struct {
		Payload *verdict `json:"tokenPayloadExternal"`
	}
	if err := call(ctx, d, endpoint, "application/json", token, body, &reply); err != nil {
		return nil, fmt.Errorf("解碼 integrity token: %w", err)
	}
	return reply.Payload, nil
}

// call 送出 POST 並讀取 JSON 回應，每次最多等 8 秒。
func call(ctx context.Context, d *core.Deps, endpoint, contentType, bearer string, body []byte, out any) error {
	ctx, cancel := context.WithTimeout(ctx, callTimeout)
	defer cancel()
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, endpoint, bytes.NewReader(body))
	if err != nil {
		return err
	}
	req.Header.Set("Content-Type", contentType)
	if bearer != "" {
		req.Header.Set("Authorization", "Bearer "+bearer)
	}
	res, err := d.HTTP.Do(req)
	if err != nil {
		return err
	}
	defer func() { _ = res.Body.Close() }()
	b, err := io.ReadAll(io.LimitReader(res.Body, maxReply))
	if err != nil {
		return err
	}
	if res.StatusCode < 200 || res.StatusCode > 299 {
		return fmt.Errorf("狀態碼 %d %s", res.StatusCode, errorCode(b))
	}
	if json.Unmarshal(b, out) != nil {
		return errors.New("回應不是預期的 JSON")
	}
	return nil
}

// errorCode 取出 Google 的錯誤代碼，例如 invalid_grant 或 PERMISSION_DENIED。說明文字不記錄。
func errorCode(body []byte) string {
	var reply struct {
		Error any `json:"error"`
	}
	_ = json.Unmarshal(body, &reply)
	if detail, ok := reply.Error.(map[string]any); ok {
		reply.Error = detail["status"]
	}
	code, _ := reply.Error.(string)
	return textx.Slice(code, 50)
}
