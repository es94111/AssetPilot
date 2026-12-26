package push

import (
	"bytes"
	"cmp"
	"context"
	"crypto/ecdsa"
	"encoding/json"
	"errors"
	"net/http"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/golang-jwt/jwt/v5"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

// apnsHosts 依 push_devices.sandbox 選擇。TestFlight 與 App Store 是正式環境，用 Xcode 直接裝的是測試環境。
var apnsHosts = [2]string{"https://api.push.apple.com", "https://api.sandbox.push.apple.com"}

const (
	defaultTopic = "com.assetpilot.assetpilot"
	apnsRenew    = 45 * time.Minute // Apple 要求 20 到 60 分鐘換一次，換得太快也會被拒絕
)

// apns 用 .p8 金鑰直接送到 Apple，需要 HTTP/2。
type apns struct {
	keyID, teamID, topic string
	key                  *ecdsa.PrivateKey
	http                 *http.Client
	now                  func() time.Time

	mu     sync.Mutex
	token  string
	signed time.Time
}

var (
	appleID     = regexp.MustCompile(`^[A-Z0-9]{10}$`)
	bundleID    = regexp.MustCompile(`^[A-Za-z0-9.-]{1,155}$`)
	deviceToken = regexp.MustCompile(`^[0-9a-f]{64,200}$`)
)

// newAPNs 讀取 APNS_KEY、APNS_KEY_ID、APNS_TEAM_ID 與選填的 APNS_TOPIC。前三個都沒有設定時回傳 nil。
func newAPNs(env config.Env, client *http.Client, now func() time.Time) (*apns, error) {
	raw, keyID, teamID := textx.Trim(env.Get("APNS_KEY")), textx.Trim(env.Get("APNS_KEY_ID")), textx.Trim(env.Get("APNS_TEAM_ID"))
	if raw == "" && keyID == "" && teamID == "" {
		return nil, nil
	}
	if !appleID.MatchString(keyID) || !appleID.MatchString(teamID) {
		return nil, errors.New("APNS_KEY_ID 與 APNS_TEAM_ID 都是 10 個大寫英數字")
	}
	topic := cmp.Or(textx.Trim(env.Get("APNS_TOPIC")), defaultTopic)
	if !bundleID.MatchString(topic) {
		return nil, errors.New("APNS_TOPIC 要填 App 的 Bundle ID")
	}
	// 部署平台常把多行的值存成一行，換行寫成 \n。
	pem := strings.NewReplacer(`\r`, "", `\n`, "\n").Replace(credential(raw, "-----BEGIN"))
	key, err := jwt.ParseECPrivateKeyFromPEM([]byte(pem))
	if err != nil { // 不帶出原本的錯誤，免得露出金鑰
		return nil, errors.New("APNS_KEY 要填 .p8 檔案的完整內容（換行可以寫成 \\n），或整個檔案的 Base64")
	}
	return &apns{keyID: keyID, teamID: teamID, topic: topic, key: key, http: client, now: now}, nil
}

// authorization 簽署給 Apple 的憑證。renew 是剛被拒絕的那一個，不能再用。
func (a *apns) authorization(renew string) (string, error) {
	a.mu.Lock()
	defer a.mu.Unlock()
	now := a.now()
	if a.token != "" && a.token != renew && now.Sub(a.signed) < apnsRenew {
		return a.token, nil
	}
	t := jwt.NewWithClaims(jwt.SigningMethodES256, jwt.MapClaims{"iss": a.teamID, "iat": now.Unix()})
	t.Header["kid"] = a.keyID
	signed, err := t.SignedString(a.key)
	if err != nil {
		return "", setupError{"無法用 APNS_KEY 簽署"}
	}
	a.token, a.signed = signed, now
	return signed, nil
}

// send 送到裝置登記的環境。Apple 說權杖不對時改試另一個環境：
// App 沒有可靠的方法知道自己屬於哪一個，試過一次之後就會記住。
func (a *apns) send(ctx context.Context, d dbq.PushDevice, m alert) (int64, error) {
	err := a.push(ctx, d, d.Sandbox, m)
	var rejected rejectedError
	if !errors.As(err, &rejected) || !strings.HasSuffix(rejected.reason, badDeviceToken) {
		return d.Sandbox, err
	}
	other := 1 - d.Sandbox
	again := a.push(ctx, d, other, m)
	if again == nil {
		return other, nil
	}
	var busy temporaryError
	if errors.As(again, &busy) { // 還不知道是不是屬於這個環境，不能怪裝置
		return d.Sandbox, again
	}
	return d.Sandbox, err
}

func (a *apns) push(ctx context.Context, d dbq.PushDevice, sandbox int64, m alert) error {
	token, err := a.authorization("")
	if err != nil {
		return err
	}
	err = a.post(ctx, token, d, sandbox, m)
	if errors.Is(err, errTokenExpired) {
		if token, err = a.authorization(token); err == nil {
			err = a.post(ctx, token, d, sandbox, m)
		}
	}
	return err
}

const badDeviceToken = "BadDeviceToken"

var errTokenExpired = setupError{"APNs ExpiredProviderToken"}

func (a *apns) post(ctx context.Context, token string, d dbq.PushDevice, sandbox int64, m alert) error {
	body, err := json.Marshal(map[string]any{
		"aps": map[string]any{
			"alert": map[string]string{"title": m.Title, "body": m.Body}, "sound": "default", "thread-id": m.Channel,
		},
		"target": m.Target,
	})
	if err != nil {
		return err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, apnsHosts[sandbox]+"/3/device/"+d.Token, bytes.NewReader(body))
	if err != nil {
		return errors.New("手機推播的裝置權杖格式不對")
	}
	for name, value := range map[string]string{
		"Authorization": "bearer " + token, "Apns-Topic": a.topic, "Apns-Push-Type": "alert", "Apns-Priority": "10",
		"Apns-Expiration": strconv.FormatInt(a.now().Add(nativeTTL).Unix(), 10), "Apns-Collapse-Id": m.Tag, "Apns-Id": ids.UUID(),
		"Content-Type": "application/json",
	} {
		req.Header.Set(name, value)
	}
	res, err := exchange(a.http, req)
	if err != nil || res.status == http.StatusOK {
		return err
	}
	return apnsFailure(res, d.UpdatedAt)
}

// apnsFailure 依 Apple 的錯誤碼分類。registered 是裝置最近一次登記的時間（毫秒）。
// https://developer.apple.com/documentation/usernotifications/handling-notification-responses-from-apns
func apnsFailure(res reply, registered int64) error {
	var failure struct {
		Reason    string `json:"reason"`
		Timestamp int64  `json:"timestamp"` // 毫秒，權杖從什麼時候開始失效
	}
	_ = json.Unmarshal(res.body, &failure)
	reason := "APNs " + textx.Slice(cmp.Or(failure.Reason, strconv.Itoa(res.status)), 60)
	switch {
	case res.status == http.StatusGone:
		if failure.Timestamp != 0 && failure.Timestamp < registered { // 失效之後 App 又登記過，以比較新的為準
			return rejectedError{reason}
		}
		return goneError{reason}
	case failure.Reason == "ExpiredProviderToken":
		return errTokenExpired
	case failure.Reason == badDeviceToken:
		return rejectedError{reason}
	case failure.Reason == "TooManyProviderTokenUpdates":
		return setupError{reason}
	case res.status == http.StatusTooManyRequests, res.status >= 500:
		return temporaryError{reason}
	}
	return setupError{reason} // 包括 DeviceTokenNotForTopic：多半是 APNS_TOPIC 填錯，不是裝置的問題
}
