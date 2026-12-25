package push

import (
	"bytes"
	"cmp"
	"context"
	"crypto/rsa"
	"encoding/base64"
	"encoding/json"
	"errors"
	"net/http"
	"net/url"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/golang-jwt/jwt/v5"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

const (
	googleToken = "https://oauth2.googleapis.com/token" //nolint:gosec // 這是網址，不是憑證
	fcmScope    = "https://www.googleapis.com/auth/firebase.messaging"
	fcmHost     = "https://fcm.googleapis.com"
)

// firebase 是 Android App 初始化 Firebase 要用的設定，由 GET /api/push/device 交給 App。
//
// 這些值不是機密，和 google-services.json 裡的相同。由伺服器提供，App 就不用把某一個專案寫死，
// 自己架站的人也可以用自己的 Firebase 專案。
type firebase struct {
	ProjectID string `json:"projectId"`
	AppID     string `json:"appId"`
	APIKey    string `json:"apiKey"`
	SenderID  string `json:"senderId"`
}

// fcm 用服務帳戶透過 FCM HTTP v1 發送。
//
// 裝置的 token 欄位存的是 Firebase 安裝識別碼（FID）。舊的 registration token 在 2026 年 6 月棄用。
type fcm struct {
	client firebase
	email  string
	key    *rsa.PrivateKey
	http   *http.Client
	now    func() time.Time

	mu      sync.Mutex
	token   string
	renewAt time.Time
}

var (
	projectID    = regexp.MustCompile(`^[a-z][a-z0-9-]{4,28}[a-z0-9]$`)
	firebaseApp  = regexp.MustCompile(`^1:([0-9]+):android:[0-9a-f]+$`)
	firebaseKey  = regexp.MustCompile(`^[A-Za-z0-9_-]{20,100}$`)
	errFCMConfig = errors.New("FCM_SERVICE_ACCOUNT 不是有效的服務帳戶金鑰（JSON 或它的 Base64）")
)

// newFCM 讀取 FCM_SERVICE_ACCOUNT、FCM_APP_ID 與 FCM_API_KEY。都沒有設定時回傳 nil。
func newFCM(env config.Env, client *http.Client, now func() time.Time) (*fcm, error) {
	raw, app, key := textx.Trim(env.Get("FCM_SERVICE_ACCOUNT")), textx.Trim(env.Get("FCM_APP_ID")), textx.Trim(env.Get("FCM_API_KEY"))
	if raw == "" && app == "" && key == "" {
		return nil, nil
	}
	if !strings.HasPrefix(raw, "{") { // 有些部署平台不能放多行或含引號的值，所以也接受 Base64
		decoded, err := base64.StdEncoding.DecodeString(raw)
		if err != nil {
			return nil, errFCMConfig
		}
		raw = string(decoded)
	}
	var account struct {
		ProjectID   string `json:"project_id"`
		ClientEmail string `json:"client_email"`
		PrivateKey  string `json:"private_key"`
	}
	if json.Unmarshal([]byte(raw), &account) != nil || account.ClientEmail == "" || !projectID.MatchString(account.ProjectID) {
		return nil, errFCMConfig
	}
	private, err := jwt.ParseRSAPrivateKeyFromPEM([]byte(account.PrivateKey))
	if err != nil {
		return nil, errFCMConfig // 不帶出原本的錯誤，免得露出金鑰
	}
	m := firebaseApp.FindStringSubmatch(app)
	if m == nil {
		return nil, errors.New("FCM_APP_ID 要填 Firebase 主控台裡 Android App 的「應用程式 ID」，例如 1:1234567890:android:abcdef")
	}
	if !firebaseKey.MatchString(key) {
		return nil, errors.New("FCM_API_KEY 要填 google-services.json 裡的 current_key")
	}
	return &fcm{client: firebase{account.ProjectID, app, key, m[1]}, email: account.ClientEmail, key: private, http: client, now: now}, nil
}

// access 換取存取權杖。快到期才換新的，好幾則一起送時只換一次。
func (f *fcm) access(ctx context.Context, renew string) (string, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	now := f.now()
	if f.token != "" && f.token != renew && now.Before(f.renewAt) {
		return f.token, nil
	}
	assertion, err := jwt.NewWithClaims(jwt.SigningMethodRS256, jwt.MapClaims{
		"iss": f.email, "scope": fcmScope, "aud": googleToken, "iat": now.Unix(), "exp": now.Add(time.Hour).Unix(),
	}).SignedString(f.key)
	if err != nil {
		return "", setupError{"無法簽署服務帳戶的憑證"}
	}
	form := url.Values{"grant_type": {"urn:ietf:params:oauth:grant-type:jwt-bearer"}, "assertion": {assertion}}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, googleToken, strings.NewReader(form.Encode()))
	if err != nil {
		return "", err
	}
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	res, err := exchange(f.http, req)
	if err != nil {
		return "", err
	}
	var login struct {
		AccessToken string `json:"access_token"`
		ExpiresIn   int    `json:"expires_in"`
		Error       string `json:"error"`
	}
	_ = json.Unmarshal(res.body, &login)
	switch {
	case res.status == http.StatusTooManyRequests || res.status >= 500:
		return "", temporaryError{"Google 登入服務回應 " + strconv.Itoa(res.status), retryAfter(res.header)}
	case res.status != http.StatusOK || login.AccessToken == "":
		return "", setupError{"Google 不接受服務帳戶（" + cmp.Or(textx.Slice(login.Error, 60), strconv.Itoa(res.status)) + "）"}
	}
	f.token, f.renewAt = login.AccessToken, now.Add(time.Duration(login.ExpiresIn)*time.Second-5*time.Minute)
	return f.token, nil
}

func (f *fcm) send(ctx context.Context, d dbq.PushDevice, a alert) (int64, error) {
	token, err := f.access(ctx, "")
	if err != nil {
		return 0, err
	}
	status, err := f.post(ctx, token, d.Token, a)
	if status == http.StatusUnauthorized { // 權杖提早失效，換一次新的
		if token, err = f.access(ctx, token); err == nil {
			_, err = f.post(ctx, token, d.Token, a)
		}
	}
	return 0, err
}

// post 只送資料，由 App 自己產生通知，才能決定鎖定畫面要顯示什麼，登出後也能不顯示。
func (f *fcm) post(ctx context.Context, token, fid string, a alert) (int, error) {
	body, err := json.Marshal(map[string]any{"message": map[string]any{
		"fid":     fid,
		"data":    map[string]string{"title": a.Title, "body": a.Body, "target": a.Target, "channel": a.Channel, "tag": a.Tag},
		"android": map[string]any{"priority": "HIGH", "ttl": strconv.Itoa(int(nativeTTL.Seconds())) + "s"},
	}})
	if err != nil {
		return 0, err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, fcmHost+"/v1/projects/"+f.client.ProjectID+"/messages:send", bytes.NewReader(body))
	if err != nil {
		return 0, err
	}
	req.Header.Set("Authorization", "Bearer "+token)
	req.Header.Set("Content-Type", "application/json")
	res, err := exchange(f.http, req)
	if err != nil || res.status == http.StatusOK {
		return res.status, err
	}
	return res.status, fcmFailure(res)
}

// fcmFailure 依官方的錯誤碼分類。https://firebase.google.com/docs/cloud-messaging/error-codes
func fcmFailure(res reply) error {
	var failure struct {
		Error struct {
			Status  string `json:"status"`
			Details []struct {
				ErrorCode string `json:"errorCode"`
			} `json:"details"`
		} `json:"error"`
	}
	_ = json.Unmarshal(res.body, &failure)
	code := ""
	for _, detail := range failure.Error.Details {
		code = cmp.Or(code, detail.ErrorCode)
	}
	reason := "FCM " + textx.Slice(cmp.Or(code, failure.Error.Status, strconv.Itoa(res.status)), 60)
	switch {
	case code == "UNREGISTERED": // 光是 404 也可能是專案不存在，不能刪掉所有人的裝置
		return goneError{reason}
	case res.status == http.StatusTooManyRequests:
		return temporaryError{reason, max(retryAfter(res.header), time.Minute)} // 超過用量時官方要求至少等一分鐘
	case res.status >= 500:
		return temporaryError{reason, retryAfter(res.header)}
	case code == "INVALID_ARGUMENT":
		return rejectedError{reason}
	}
	return setupError{reason}
}
