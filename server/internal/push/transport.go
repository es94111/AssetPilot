package push

import (
	"bytes"
	"context"
	"errors"
	"io"
	"net/http"
	"net/netip"
	"strconv"
	"strings"
	"time"

	"github.com/es94111/AssetPilot/server/internal/webhooks"
)

const sendTimeout = 10 * time.Second // WEB_PUSH_REQUEST_TIMEOUT_MS，從查網域到讀完回應

type (
	resolver  func(ctx context.Context, hostname string, timeout time.Duration) []netip.Addr
	connector func(addr netip.Addr) http.RoundTripper
)

// statusError 是推播服務回覆的非 2xx 狀態碼。
type statusError int

func (statusError) Error() string { return "Received unexpected push service response" }

type deadlineError struct{}

func (deadlineError) Error() string {
	return "Web Push request exceeded " + strconv.FormatInt(sendTimeout.Milliseconds(), 10) + "ms absolute deadline"
}

// expired 對應 isExpiredSubscriptionStatus。
func expired(err error) bool {
	var status statusError
	return errors.As(err, &status) && (status == http.StatusNotFound || status == http.StatusGone)
}

// send 對應 defaultPushTransport，不跟隨轉址。
//
// 錯誤文字會存進發送紀錄並顯示在測試通知的結果，不能帶出完整端點：它就是可以用來推播的憑證。
func (s *Service) send(ctx context.Context, keys vapid, sub subscription, payload []byte) error {
	body, err := encrypt(sub.p256dh, sub.auth, payload)
	if err != nil {
		return err
	}
	ctx, cancel := context.WithTimeout(ctx, sendTimeout)
	defer cancel()
	err = s.post(ctx, keys, sub.endpoint, body)
	if err != nil && ctx.Err() != nil {
		return deadlineError{}
	}
	return err
}

func (s *Service) post(ctx context.Context, keys vapid, endpoint string, body []byte) error {
	to, err := parseEndpoint(endpoint)
	if err != nil {
		return errors.New("不支援此推播服務端點")
	}
	href, err := webhooks.ValidateURL(endpoint) // 路徑的跳脫方式和 Node 相同
	if err != nil {
		return err
	}
	path, ok := strings.CutPrefix(href, to.origin())
	if !ok || !strings.HasPrefix(path, "/") {
		return errors.New("不支援此推播服務端點")
	}
	addr, err := s.address(ctx, to.host)
	if err != nil {
		return err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, to.origin()+"/", bytes.NewReader(body))
	if err != nil {
		return errors.New("推播端點格式不正確")
	}
	path, _, _ = strings.Cut(path, "#")
	webhooks.SetPath(req.URL, path)
	req.Header = http.Header{
		"Ttl": {"43200"}, "Urgency": {"normal"}, "Content-Type": {"application/octet-stream"}, "Content-Encoding": {"aes128gcm"},
		"User-Agent": {""}, // 不送 User-Agent，和 Node 相同
	}
	// 舊的 GCM 端點不支援 VAPID，web-push 也不附上簽章。
	if !strings.HasPrefix(endpoint, "https://android.googleapis.com/gcm/send") {
		signature, err := keys.authorization(to.origin(), subject(s.d.Env), s.d.Now())
		if err != nil {
			return err
		}
		req.Header.Set("Authorization", signature)
	}
	res, err := s.connect(addr).RoundTrip(req)
	if err != nil {
		return transportError(req, err)
	}
	// 101 之後是另一個協定，不能等它把 HTTP 本文送完。
	if res.StatusCode == http.StatusSwitchingProtocols {
		_ = res.Body.Close()
		return statusError(res.StatusCode)
	}
	// 對方要完整回覆才算收到，和 Node 相同。
	_, err = io.Copy(io.Discard, res.Body)
	if err = errors.Join(err, res.Body.Close()); err != nil {
		return transportError(req, err)
	}
	if res.StatusCode < 200 || res.StatusCode > 299 {
		return statusError(res.StatusCode)
	}
	return nil
}

// 連線錯誤可能包含請求網址或標頭，不能原樣寫進發送紀錄。
func transportError(req *http.Request, err error) error {
	message := err.Error()
	auth := req.Header.Get("Authorization")
	if strings.Contains(message, req.URL.RequestURI()) || auth != "" && strings.Contains(message, auth) {
		return errors.New("推播服務連線失敗")
	}
	return err
}

// address 查出推播服務的所有位址，全部是公開位址才選一個連線。
// 檢查和連線用同一次查詢的結果，網域之後改指向內網也沒有用。
func (s *Service) address(ctx context.Context, host string) (netip.Addr, error) {
	found := s.resolve(ctx, host, sendTimeout)
	if len(found) == 0 {
		return netip.Addr{}, errors.New("無法解析推播服務的網域")
	}
	chosen := found[0]
	for _, addr := range found {
		if webhooks.IsBlockedIPAddress(addr.String()) {
			return netip.Addr{}, errors.New("推播服務的網域指向內部或保留位址，已停止連線")
		}
		if addr.Is4() && !chosen.Is4() { // 部署環境可能只有 IPv4 能連外
			chosen = addr
		}
	}
	return chosen, nil
}
