package webhooks

import (
	"context"
	"crypto/tls"
	"fmt"
	"net"
	"net/http"
	"net/netip"
	"syscall"
	"time"

	"github.com/es94111/AssetPilot/server/internal/core"
)

// ResolveTargetAddresses 對應 resolveTargetAddresses。hostname 不含 IPv6 的中括號，已經是 IP 時直接回傳。
// 查詢失敗、逾時或沒有結果都回傳 nil。Webhook 用 5 秒，通知辨識用 3 秒。
//
// 只要有任何一個位址被 IsBlockedIPAddress 擋下，就不能連線。
// 雙站比對的測試版不查詢網域，固定回傳一個公開位址，由 bridge.mjs 代為查詢。
func ResolveTargetAddresses(ctx context.Context, hostname string, timeout time.Duration) []netip.Addr {
	if addr, err := netip.ParseAddr(hostname); err == nil {
		return []netip.Addr{addr}
	}
	return lookup(ctx, hostname, timeout)
}

// PinnedTransport 回傳只會連到 addr 的 Transport，要求的網址仍用原本的主機名稱，
// Host 標頭和憑證檢查才會正確。實際連線的那一刻會再檢查一次位址，被擋的位址連不出去。
//
// 每次請求都用新的連線，只用 HTTP/1.1，也不要求壓縮。標準庫會自動加上 User-Agent，
// Node 不會。要完全相同時把 User-Agent 設成空字串。
// 直接呼叫 RoundTrip 就不會跟隨轉址，改用 http.Client 時要自己設定 CheckRedirect。
//
// 有多個位址時先挑 IPv4，和 Node 相同。雙站比對的測試版會改用 d.HTTP 的模擬連線。
func PinnedTransport(d *core.Deps, addr netip.Addr) http.RoundTripper { return pinned(d, addr) }

type dialFunc func(ctx context.Context, network, address string) (net.Conn, error)

// guardedDial 只能連到 addr。Control 在每次真正連線之前執行，看到的是作業系統要連的位址。
func guardedDial(addr netip.Addr) dialFunc {
	dialer := &net.Dialer{Control: func(_, address string, _ syscall.RawConn) error {
		got, err := netip.ParseAddrPort(address)
		if err != nil || got.Addr().Unmap() != addr.Unmap() || IsBlockedIPAddress(got.Addr().String()) {
			return fmt.Errorf("已阻止連線到非公開位址 %s", address)
		}
		return nil
	}}
	return dialer.DialContext
}

// newTransport 沿用 base 的憑證設定，但不沿用連線。連線池用 IP 分組時，
// 不同主機可能共用只替前一個主機檢查過憑證的連線。
func newTransport(base http.RoundTripper, addr netip.Addr, dial dialFunc) *http.Transport {
	t, ok := base.(*http.Transport)
	if ok {
		t = t.Clone()
	} else {
		t = &http.Transport{}
	}
	if t.TLSClientConfig == nil {
		t.TLSClientConfig = &tls.Config{MinVersion: tls.VersionTLS12}
	}
	// 目標由使用者指定，必須驗證該主機，也不能提供其他服務的用戶端憑證。
	t.TLSClientConfig.ServerName = ""
	t.TLSClientConfig.InsecureSkipVerify = false
	t.TLSClientConfig.Certificates, t.TLSClientConfig.GetClientCertificate = nil, nil
	t.TLSClientConfig.NextProtos = []string{"http/1.1"}
	t.ForceAttemptHTTP2 = false
	t.Protocols = new(http.Protocols)
	t.Protocols.SetHTTP1(true)
	t.TLSNextProto = nil
	t.Proxy, t.DialTLSContext = nil, nil
	t.DialTLS = nil //nolint:staticcheck // 這個舊欄位也能繞過 DialContext
	t.DisableKeepAlives, t.DisableCompression = true, true
	t.MaxResponseHeaderBytes = 16 << 10 // 和 Node 相同
	t.DialContext = func(ctx context.Context, network, address string) (net.Conn, error) {
		_, port, err := net.SplitHostPort(address)
		if err != nil {
			return nil, err
		}
		return dial(ctx, network, net.JoinHostPort(addr.String(), port))
	}
	return t
}
