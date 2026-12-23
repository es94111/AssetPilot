package webhooks

import (
	"context"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/netip"
	"net/url"
	"regexp"
	"strconv"
	"strings"
	"time"

	"github.com/es94111/AssetPilot/server/internal/textx"
)

const (
	lookupTimeout = 5 * time.Second
	sendTimeout   = 10 * time.Second
	maxResponse   = 500 // 存下的回應內容，以 JavaScript 的字元數計算
)

// message 是要送出的一筆事件。
type message struct {
	url, secret, id, event, body string
}

// result 是一次投遞的結果，對應 WebhookDeliveryResult。
// status 是 0 代表連線失敗，可以重試；blocked 代表被安全規則擋下，不再重試。
type result struct {
	ok      bool
	status  int
	body    string
	err     string
	blocked bool
}

func blockedResult(status int, reason string) result {
	return result{status: status, err: reason, blocked: true}
}

var controls = regexp.MustCompile(`[\x00-\x1f\x7f]+`)

// send 對應 sendWebhookPayload：檢查網址與查到的每一個位址，再直接連到檢查過的位址。
// 只送一次，也不跟隨轉址，簽章與內容才不會被帶到沒有檢查過的主機。
func (s *Service) send(ctx context.Context, m message, timeout time.Duration) result {
	target, invalid := validate(m.url)
	if invalid != nil {
		return blockedResult(0, "Webhook 目標網址未通過投遞前驗證："+invalid.Message)
	}
	addrs := s.resolve(ctx, target.hostname, lookupTimeout)
	if len(addrs) == 0 {
		return result{err: "無法解析 Webhook 目標主機名"}
	}
	for _, addr := range addrs {
		if IsBlockedIPAddress(addr.String()) {
			return blockedResult(0, "Webhook 目標主機名解析到非公開位址（"+addr.String()+"），已阻止投遞以避免 SSRF")
		}
	}
	// 部署環境可能只有 IPv4 能連外，所以先挑 IPv4。
	addr := addrs[0]
	for _, a := range addrs {
		if a.Is4() {
			addr = a
			break
		}
	}
	// 期限包含連線、送出與讀完回應，對方慢慢送也不能延長，否則會超過租約而重複投遞。
	ctx, cancel := context.WithTimeout(ctx, timeout)
	defer cancel()
	failed := func(err error) result {
		if errors.Is(ctx.Err(), context.DeadlineExceeded) {
			return result{err: fmt.Sprintf("Webhook 投遞逾時（%dms）", timeout.Milliseconds())}
		}
		return result{err: err.Error()}
	}
	req, err := s.request(ctx, target, m)
	if err != nil {
		return failed(err)
	}
	res, err := s.transport(addr).RoundTrip(req)
	if err != nil {
		return failed(err)
	}
	defer func() { _ = res.Body.Close() }()
	switch {
	case res.StatusCode >= 300 && res.StatusCode < 400:
		location := textx.FromLatin1(res.Header.Get("Location"))
		if location == "" {
			location = "(未提供 Location)"
		}
		location = textx.Slice(controls.ReplaceAllString(location, " "), 200)
		return blockedResult(res.StatusCode, fmt.Sprintf("Webhook 目標回應 HTTP %d 重新導向至 %s；依安全政策不跟隨重新導向", res.StatusCode, location))
	case res.StatusCode == http.StatusSwitchingProtocols:
		return result{status: res.StatusCode, err: "Webhook 目標回應 HTTP 101 Upgrade；不支援協定升級"}
	}
	// 一個 JavaScript 字元最多 3 個位元組。後面的內容讀完就丟，確認對方有完整送完。
	kept, err := io.ReadAll(io.LimitReader(res.Body, 3*maxResponse))
	if err == nil {
		_, err = io.Copy(io.Discard, res.Body)
	}
	if err != nil {
		return failed(errors.New("Webhook 回應未完整即中斷連線")) //nolint:staticcheck // 會存進投遞紀錄，文字和 Node 相同
	}
	out := result{ok: res.StatusCode >= 200 && res.StatusCode < 300, status: res.StatusCode, body: textx.Slice(string([]rune(string(kept))), maxResponse)}
	if !out.ok {
		out.err = "HTTP " + strconv.Itoa(res.StatusCode)
	}
	return out
}

func (s *Service) request(ctx context.Context, target endpoint, m message) (*http.Request, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, "https://"+target.host+"/", strings.NewReader(m.body))
	if err != nil {
		return nil, err
	}
	SetPath(req.URL, target.path)
	seconds := s.d.Now().Unix()
	// 標頭名稱照原本的大小寫直接寫入，Header.Set 會改成 X-Assetpilot-Event。
	req.Header = http.Header{
		"Content-Type":           {"application/json"},
		"X-AssetPilot-Event":     {m.event},
		"X-AssetPilot-Delivery":  {m.id},
		"X-AssetPilot-Timestamp": {strconv.FormatInt(seconds, 10)},
		"X-AssetPilot-Signature": {sign(m.secret, m.body, seconds)},
		"User-Agent":             {""}, // 不送 User-Agent，和 Node 相同
	}
	return req, nil
}

// SetPath 讓送出的路徑和 Node 一字不差。標準庫會改寫它認為需要跳脫的字元，
// 這時改放在 Opaque。雙斜線開頭的 Opaque 會被當成主機，只能維持標準庫的寫法。
func SetPath(u *url.URL, path string) {
	raw, query, hasQuery := strings.Cut(path, "?")
	u.RawPath, u.RawQuery = raw, query
	u.ForceQuery = hasQuery && query == ""
	decoded, err := url.PathUnescape(raw)
	if u.Path = decoded; err != nil {
		u.Path = raw
	}
	if u.EscapedPath() != raw && !strings.HasPrefix(raw, "//") {
		u.Opaque = raw
	}
}

// 重試策略：第 n 次失敗後等 30 秒 × 4^(n-1)，最多 1 小時，總共嘗試 5 次。
const (
	maxAttempts = 5
	retryBase   = 30 * time.Second
	retryMax    = time.Hour
)

// nextRetry 對應 nextRetryAt，已達上限時 ok 是 false。
func nextRetry(attempt, nowMS int64) (at int64, ok bool) {
	if attempt >= maxAttempts {
		return 0, false
	}
	delay := retryBase
	for range attempt - 1 {
		delay = min(delay*4, retryMax)
	}
	return nowMS + delay.Milliseconds(), true
}

// retryable 對應 isRetryableStatus：連線失敗、429 與 5xx 可以重試，其他 4xx 不重試。
func retryable(status int) bool {
	return status <= 0 || status == http.StatusTooManyRequests || status >= 500
}

type (
	resolver  func(ctx context.Context, hostname string, timeout time.Duration) []netip.Addr
	connector func(addr netip.Addr) http.RoundTripper
)
