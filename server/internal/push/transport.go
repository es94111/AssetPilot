package push

import (
	"bytes"
	"context"
	"crypto/tls"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/netip"
	"net/url"
	"slices"
	"strings"
	"time"
)

const sendTimeout = 10 * time.Second // WEB_PUSH_REQUEST_TIMEOUT_MS，從查網域到讀完回應

// statusError 是推播服務回覆的非 2xx 狀態碼。
type statusError int

func (statusError) Error() string { return "Received unexpected push service response" }

// expired 對應 isExpiredSubscriptionStatus。
func expired(err error) bool {
	var status statusError
	return errors.As(err, &status) && (status == http.StatusNotFound || status == http.StatusGone)
}

// send 對應 defaultPushTransport。錯誤文字會存進發送紀錄，不能帶出完整端點。
func (s *Service) send(ctx context.Context, keys vapid, sub subscription, payload []byte) error {
	to, err := parseEndpoint(sub.endpoint)
	if err != nil {
		return errors.New("不支援此推播服務端點")
	}
	body, err := encrypt(sub.p256dh, sub.auth, payload)
	if err != nil {
		return err
	}
	client, err := s.client()
	if err != nil {
		return err
	}
	ctx, cancel := context.WithTimeout(ctx, sendTimeout)
	defer cancel()
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, to.origin()+to.path, bytes.NewReader(body))
	if err != nil {
		return errors.New("推播端點格式不正確")
	}
	req.Header.Set("TTL", "43200")
	req.Header.Set("Urgency", "normal")
	req.Header.Set("Content-Type", "application/octet-stream")
	req.Header.Set("Content-Encoding", "aes128gcm")
	// 舊的 GCM 端點不支援 VAPID，web-push 也不附上簽章。
	if !strings.HasPrefix(sub.endpoint, "https://android.googleapis.com/gcm/send") {
		signature, err := keys.authorization(to.origin(), subject(s.d.Env), s.d.Now())
		if err != nil {
			return err
		}
		req.Header.Set("Authorization", signature)
	}
	res, err := client.Do(req)
	if err != nil {
		return describe(ctx, err)
	}
	// 讀完整個回應，連線才能重複使用。
	_, err = io.Copy(io.Discard, res.Body)
	if err = errors.Join(err, res.Body.Close()); err != nil {
		return describe(ctx, err)
	}
	if res.StatusCode < 200 || res.StatusCode > 299 {
		return statusError(res.StatusCode)
	}
	return nil
}

// describe 拿掉標準庫錯誤裡的網址：完整端點就是可以用來推播的憑證。
func describe(ctx context.Context, err error) error {
	if ctx.Err() != nil {
		return fmt.Errorf("Web Push request exceeded %dms absolute deadline", sendTimeout.Milliseconds())
	}
	var wrapped *url.Error
	if errors.As(err, &wrapped) {
		return wrapped.Err
	}
	return err
}

type resolver func(ctx context.Context, network, host string) ([]netip.Addr, error)

type dialer func(ctx context.Context, network, address string) (net.Conn, error)

// newClient 建立只連到公開位址、也不跟隨轉址的用戶端。
//
// 測試與雙站比對的替身自己回應請求，用 SimulatesNetwork 標明（見 objectstore.Simulator）。
// 其他型別一律拒絕，免得日後包了一層 Transport 就默默失去位址檢查。
func newClient(base *http.Client, lookup resolver) (*http.Client, error) {
	out := &http.Client{CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
	switch t := base.Transport.(type) {
	case interface{ SimulatesNetwork() }:
		out.Transport = base.Transport
	case *http.Transport:
		dial := dialer(t.DialContext)
		if dial == nil {
			dial = new(net.Dialer).DialContext
		}
		t = t.Clone()
		// 經過代理伺服器或其他撥號函式就檢查不到真正的位址。
		t.Proxy, t.DialTLSContext = nil, nil
		t.DialContext = guard(lookup, dial)
		// web-push 只用 HTTP/1.1，照樣才不會遇到沒驗證過的推播服務行為。
		t.ForceAttemptHTTP2, t.Protocols = false, nil
		t.TLSNextProto = map[string]func(string, *tls.Conn) http.RoundTripper{}
		out.Transport = t
	default:
		return nil, fmt.Errorf("推播不支援這種對外連線：%T", base.Transport)
	}
	return out, nil
}

// guard 先查出網域的所有位址，全部是公開位址才直接連到其中一個。
// 檢查和連線用同一次查詢的結果，網域之後改指向內網也沒有用。
func guard(lookup resolver, dial dialer) dialer {
	return func(ctx context.Context, network, address string) (net.Conn, error) {
		host, port, err := net.SplitHostPort(address)
		if err != nil {
			return nil, err
		}
		found, err := lookup(ctx, "ip", host)
		if err != nil {
			return nil, err
		}
		if len(found) == 0 || slices.ContainsFunc(found, internal) {
			return nil, errors.New("推播服務的網域指向內部或保留位址，已停止連線")
		}
		// 部署環境可能只有 IPv4 對外路由，先試 IPv4。
		slices.SortStableFunc(found, func(a, b netip.Addr) int { return a.Unmap().BitLen() - b.Unmap().BitLen() })
		var failed error
		for _, ip := range found {
			conn, err := dial(ctx, network, net.JoinHostPort(ip.String(), port))
			if err == nil {
				return conn, nil
			}
			failed = errors.Join(failed, err)
		}
		return nil, failed
	}
}

func prefixes(list ...string) (out []netip.Prefix) {
	for _, p := range list {
		out = append(out, netip.MustParsePrefix(p))
	}
	return out
}

var (
	nat64      = netip.MustParsePrefix("64:ff9b::/96")
	globalIPv6 = netip.MustParsePrefix("2000::/3")
	reserved   = prefixes(
		"0.0.0.0/8", "10.0.0.0/8", "100.64.0.0/10", "127.0.0.0/8", "169.254.0.0/16", "172.16.0.0/12", "192.0.0.0/24",
		"192.0.2.0/24", "192.88.99.0/24", "192.168.0.0/16", "198.18.0.0/15", "198.51.100.0/24", "203.0.113.0/24", "224.0.0.0/3",
		"2001::/23", "2001:db8::/32", "2002::/16", "3fff::/20",
	)
)

// internal 判斷位址是不是內網、本機或保留範圍，清單與 lib/apiTokenCore.ts 的 isBlockedIpAddress 相同。
// 只多擋已停用的 6to4（2002::/16）。
func internal(ip netip.Addr) bool {
	ip = ip.Unmap()
	if nat64.Contains(ip) { // 只有 IPv6 的網路用它連到 IPv4，要檢查裡面的位址
		b := ip.As16()
		ip = netip.AddrFrom4([4]byte(b[12:]))
	}
	if !ip.IsValid() || ip.Zone() != "" || (ip.Is6() && !globalIPv6.Contains(ip)) {
		return true
	}
	return slices.ContainsFunc(reserved, func(p netip.Prefix) bool { return p.Contains(ip) })
}
