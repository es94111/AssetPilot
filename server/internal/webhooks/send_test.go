package webhooks

import (
	"context"
	"crypto/tls"
	"encoding/json/v2"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"net/netip"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
)

const (
	publicIPv4 = "93.184.216.34"
	publicIPv6 = "2606:2800:220:1::1"
)

// network 代替外部網路：網域由 hosts 決定，連到公開位址時改接本機的測試伺服器。
type network struct {
	hosts map[string][]string
	port  string
	https *httptest.Server

	mu      sync.Mutex
	lookups []string
	dialed  []string
}

func (n *network) resolve(_ context.Context, host string, _ time.Duration) []netip.Addr {
	if addr, err := netip.ParseAddr(host); err == nil {
		return []netip.Addr{addr}
	}
	n.mu.Lock()
	defer n.mu.Unlock()
	n.lookups = append(n.lookups, host)
	var out []netip.Addr
	for _, s := range n.hosts[host] {
		out = append(out, netip.MustParseAddr(s))
	}
	return out
}

func (n *network) connect(addr netip.Addr) http.RoundTripper {
	return newTransport(n.https.Client().Transport, addr, func(ctx context.Context, network, address string) (net.Conn, error) {
		n.mu.Lock()
		n.dialed = append(n.dialed, address)
		n.mu.Unlock()
		return new(net.Dialer).DialContext(ctx, network, n.https.Listener.Addr().String())
	})
}

func (n *network) connections() []string {
	n.mu.Lock()
	defer n.mu.Unlock()
	return append([]string{}, n.dialed...)
}

// newNetwork 啟動一個有合法測試憑證的 example.com。
func newNetwork(t *testing.T, h http.HandlerFunc) *network {
	t.Helper()
	server := httptest.NewTLSServer(h)
	t.Cleanup(server.Close)
	_, port, err := net.SplitHostPort(server.Listener.Addr().String())
	if err != nil {
		t.Fatal(err)
	}
	return &network{hosts: map[string][]string{"example.com": {publicIPv4}}, port: port, https: server}
}

var testNow = time.UnixMilli(1_798_000_000_123)

func sender(n *network) *Service {
	return &Service{
		d:       &core.Deps{Now: func() time.Time { return testNow }, HTTP: n.https.Client(), Env: config.FromMap(nil)},
		resolve: n.resolve, transport: n.connect,
	}
}

func testMessage(url string) message {
	return message{url: url, secret: "whsec_test", id: "dl_1", event: "transaction.updated", body: `{"id":"tx1","note":"午餐 <&>"}`}
}

func TestAuditMetadataOmitsWebhookURL(t *testing.T) {
	sub := subscription{ID: "sub", URL: "https://hooks.example.test/private-path?token=private-query", Events: []string{"transaction.created"}}
	got, err := json.Marshal(metadata(sub))
	if err != nil || string(got) != `{"webhook_subscription_id":"sub","webhook_events":"transaction.created"}` {
		t.Error("稽核只能記錄訂閱編號與事件名稱")
	}
}

func TestEmbeddedIPv4Prefixes(t *testing.T) {
	for _, ip := range []string{"::808:808", "::ffff:808:808", "::ffff:0:808:808", "64:ff9b::808:808"} {
		if IsBlockedIPAddress(ip) {
			t.Errorf("誤擋公開位址 %s", ip)
		}
	}
	if !IsBlockedIPAddress("::1234:808:808") {
		t.Error("其他保留前綴不能只看最後 32 位元")
	}
}

func TestPinnedTransportIsolatesTLSSettings(t *testing.T) {
	base := &http.Transport{
		DialTLS: func(string, string) (net.Conn, error) { return nil, net.ErrClosed }, //nolint:staticcheck // 確認舊版連線函式也不會被沿用
		TLSClientConfig: &tls.Config{
			ServerName: "unrelated.example.test", Certificates: []tls.Certificate{{}}, MinVersion: tls.VersionTLS13,
		},
	}
	pinned := newTransport(base, netip.MustParseAddr(publicIPv4), nil)
	cfg := pinned.TLSClientConfig
	if pinned.DialTLS != nil || pinned.DialTLSContext != nil { //nolint:staticcheck // 同上
		t.Error("自訂 TLS 連線不能略過已檢查的位址")
	}
	if cfg.ServerName != "" || len(cfg.Certificates) != 0 || cfg.MinVersion != tls.VersionTLS13 || base.TLSClientConfig.ServerName == "" {
		t.Error("必須驗證實際主機，不得外送共用用戶端憑證或修改其設定")
	}
}

func TestDeliveredRequest(t *testing.T) {
	var got *http.Request
	var body string
	n := newNetwork(t, func(w http.ResponseWriter, r *http.Request) {
		b, _ := io.ReadAll(r.Body)
		got, body = r, string(b)
		w.WriteHeader(201)
		_, _ = io.WriteString(w, `{"received":true}`)
	})
	m := testMessage("https://example.com/hooks/a%2Fb|c?tenant=a&x='")
	r := sender(n).send(t.Context(), m, time.Second)
	if want := (result{ok: true, status: 201, body: `{"received":true}`}); r != want {
		t.Fatalf("得到 %+v", r)
	}
	if body != m.body || got.ContentLength != int64(len(m.body)) || got.RequestURI != "/hooks/a%2Fb|c?tenant=a&x=%27" || got.Host != "example.com" || got.Proto != "HTTP/1.1" {
		t.Errorf("%q %d %s %s %s", body, got.ContentLength, got.RequestURI, got.Host, got.Proto)
	}
	want := http.Header{
		"Content-Type": {"application/json"}, "Content-Length": {"32"}, "Connection": {"close"},
		"X-Assetpilot-Event": {"transaction.updated"}, "X-Assetpilot-Delivery": {"dl_1"}, "X-Assetpilot-Timestamp": {"1798000000"},
		"X-Assetpilot-Signature": {sign("whsec_test", body, 1798000000)}, // 簽的就是收到的位元組
	}
	want["Content-Length"] = []string{got.Header.Get("Content-Length")}
	for name, values := range got.Header {
		if len(values) != 1 || len(want[name]) != 1 || values[0] != want[name][0] {
			t.Errorf("標頭 %s 是 %q，應為 %q", name, values, want[name])
		}
	}
	if len(got.Header) != len(want) {
		t.Errorf("標頭 %v，應為 %v", got.Header, want)
	}
	if d := n.connections(); len(d) != 1 || d[0] != publicIPv4+":443" {
		t.Errorf("連到 %v", d)
	}
}

// 伺服器看到的標頭名稱會被標準庫改成 X-Assetpilot-Event，所以另外檢查送出前的寫法。
func TestHeaderNamesKeepTheirCase(t *testing.T) {
	n := newNetwork(t, nil)
	target, _ := validate("https://example.com/")
	req, err := sender(n).request(t.Context(), target, testMessage(""))
	if err != nil {
		t.Fatal(err)
	}
	var wire strings.Builder
	if err := req.Write(&wire); err != nil {
		t.Fatal(err)
	}
	for _, name := range []string{"X-AssetPilot-Signature: t=1798000000,v1=", "X-AssetPilot-Timestamp: 1798000000", "X-AssetPilot-Event: ", "X-AssetPilot-Delivery: dl_1"} {
		if !strings.Contains(wire.String(), "\r\n"+name) {
			t.Errorf("沒有 %s：\n%s", name, wire.String())
		}
	}
	if strings.Contains(wire.String(), "User-Agent") {
		t.Error("Node 不送 User-Agent")
	}
}

func TestRedirectsAreNotFollowed(t *testing.T) {
	var internal atomic.Int32
	trap := httptest.NewServer(http.HandlerFunc(func(http.ResponseWriter, *http.Request) { internal.Add(1) }))
	defer trap.Close()
	for _, status := range []int{300, 301, 302, 303, 304, 307, 308} {
		for _, location := range []string{trap.URL + "/steal", "http://169.254.169.254/latest", "https://example.com/again", ""} {
			var hits atomic.Int32
			n := newNetwork(t, func(w http.ResponseWriter, _ *http.Request) {
				hits.Add(1)
				if location != "" {
					w.Header().Set("Location", location)
				}
				w.WriteHeader(status)
			})
			r := sender(n).send(t.Context(), testMessage("https://example.com/hooks"), time.Second)
			if location == "" {
				location = "(未提供 Location)"
			}
			if r.ok || !r.blocked || r.status != status || r.body != "" || !strings.HasSuffix(r.err, "重新導向至 "+location+"；依安全政策不跟隨重新導向") {
				t.Errorf("%d %s 得到 %+v", status, location, r)
			}
			if hits.Load() != 1 || len(n.connections()) != 1 {
				t.Errorf("%d 送了 %d 次", status, hits.Load())
			}
		}
	}
	if internal.Load() != 0 {
		t.Error("跟隨轉址連到內網")
	}
}

// INT-06：網域查到本機、內網或保留位址時不連線。只要有一個就拒絕，不能挑其他位址。
func TestPrivateAnswersAreNeverDialed(t *testing.T) {
	n := newNetwork(t, func(http.ResponseWriter, *http.Request) { t.Error("不應連線") })
	for _, answers := range [][]string{
		{"127.0.0.1"}, {"10.1.2.3"}, {"192.168.0.1"}, {"172.16.0.1"}, {"169.254.169.254"}, {"100.64.0.1"}, {"0.0.0.0"}, {"::1"}, {"fe80::1"}, {"fd00::1"},
		{"::ffff:127.0.0.1"}, {"::ffff:10.0.0.1"}, {"64:ff9b::7f00:1"}, {"64:ff9b::a9fe:a9fe"}, {"2002:7f00:1::"}, {"fec0::1"}, {"2001:db8::1"}, {"3fff::1"}, {"fe80::1%eth0"},
		{publicIPv4, "fd00::1"}, {"10.0.0.1", publicIPv4}, {publicIPv6, publicIPv4, "127.0.0.1"},
	} {
		n.hosts["example.com"] = answers
		r := sender(n).send(t.Context(), testMessage("https://example.com/hooks"), time.Second)
		if r.ok || !r.blocked || r.status != 0 || !strings.Contains(r.err, "非公開位址（") {
			t.Errorf("%v 得到 %+v", answers, r)
		}
	}
	for _, url := range []string{
		"https://127.0.0.1/", "https://0x7f.1/", "https://2130706433/", "https://10.0.0.5/", "https://[::1]/", "https://[::ffff:7f00:1]/", "https://[fd00::1]:8443/",
		"https://localhost./", "https://ｌｏｃａｌｈｏｓｔ/", "http://example.com/", "https://user:pass@example.com/", "壞掉的網址",
	} {
		if r := sender(n).send(t.Context(), testMessage(url), time.Second); !r.blocked || !strings.HasPrefix(r.err, "Webhook 目標網址未通過投遞前驗證：") {
			t.Errorf("%s 得到 %+v", url, r)
		}
	}
	if d := n.connections(); len(d) != 0 {
		t.Errorf("連到 %v", d)
	}
}

// 第二次查詢會改回內網位址的網域：只查一次，而且連的就是檢查過的那個位址。
func TestRebindingUsesTheCheckedAddress(t *testing.T) {
	n := newNetwork(t, func(http.ResponseWriter, *http.Request) {})
	s := sender(n)
	calls := 0
	s.resolve = func(context.Context, string, time.Duration) []netip.Addr {
		if calls++; calls > 1 {
			return []netip.Addr{netip.MustParseAddr("127.0.0.1")}
		}
		return []netip.Addr{netip.MustParseAddr(publicIPv6), netip.MustParseAddr(publicIPv4)}
	}
	if r := s.send(t.Context(), testMessage("https://example.com:8443/"), time.Second); !r.ok {
		t.Fatalf("%+v", r)
	}
	if d := n.connections(); calls != 1 || len(d) != 1 || d[0] != publicIPv4+":8443" { // 有 IPv4 就先用
		t.Errorf("查了 %d 次，連到 %v", calls, d)
	}
	s.resolve = func(context.Context, string, time.Duration) []netip.Addr {
		return []netip.Addr{netip.MustParseAddr(publicIPv6)}
	}
	if r := s.send(t.Context(), testMessage("https://example.com/"), time.Second); !r.ok || n.connections()[1] != "["+publicIPv6+"]:443" {
		t.Errorf("%+v %v", r, n.connections())
	}
}

// 就算前面的檢查有漏洞，連線的那一刻仍會擋下。
func TestConnectionTimeGuard(t *testing.T) {
	var hits atomic.Int32
	server := httptest.NewTLSServer(http.HandlerFunc(func(http.ResponseWriter, *http.Request) { hits.Add(1) }))
	defer server.Close()
	loopback := netip.MustParseAddrPort(server.Listener.Addr().String())
	d := &core.Deps{HTTP: server.Client()}
	req := func() *http.Request {
		r, err := http.NewRequestWithContext(t.Context(), http.MethodGet, server.URL, nil)
		if err != nil {
			t.Fatal(err)
		}
		return r
	}
	if res, err := PinnedTransport(d, loopback.Addr()).RoundTrip(req()); err == nil || !strings.Contains(err.Error(), "已阻止連線到非公開位址") {
		if err == nil {
			_ = res.Body.Close()
		}
		t.Errorf("連到本機得到 %v", err)
	}
	// 固定的位址和實際要連的不同時也要擋下。
	if conn, err := guardedDial(netip.MustParseAddr(publicIPv4))(t.Context(), "tcp", loopback.String()); err == nil {
		_ = conn.Close()
		t.Error("連到沒有檢查過的位址")
	}
	if hits.Load() != 0 {
		t.Error("請求送到了本機")
	}
}

// 憑證要屬於網址上的主機，不能因為改用 IP 連線就略過檢查。
func TestCertificateMustMatchHostname(t *testing.T) {
	n := newNetwork(t, func(http.ResponseWriter, *http.Request) { t.Error("憑證不符仍送出內容") })
	n.hosts["other.test"] = []string{publicIPv4}
	if r := sender(n).send(t.Context(), testMessage("https://other.test/"), time.Second); r.ok || r.blocked || r.status != 0 || !strings.Contains(r.err, "certificate") {
		t.Errorf("%+v", r)
	}
}

func TestResponses(t *testing.T) {
	reply := func(status int, body string) http.HandlerFunc {
		return func(w http.ResponseWriter, _ *http.Request) {
			w.WriteHeader(status)
			_, _ = io.WriteString(w, body)
		}
	}
	moon := strings.Repeat("🌕", 1000)
	for name, c := range map[string]struct {
		h    http.HandlerFunc
		want result
	}{
		"500":  {reply(500, "nope"), result{status: 500, body: "nope", err: "HTTP 500"}},
		"429":  {reply(429, ""), result{status: 429, err: "HTTP 429"}},
		"404":  {reply(404, "nope"), result{status: 404, body: "nope", err: "HTTP 404"}},
		"很長":   {reply(200, strings.Repeat("x", 5000)), result{ok: true, status: 200, body: strings.Repeat("x", 500)}},
		"中文":   {reply(200, strings.Repeat("字", 5000)), result{ok: true, status: 200, body: strings.Repeat("字", 500)}},
		"表情符號": {reply(200, moon), result{ok: true, status: 200, body: moon[:250*4]}},
		"亂碼":   {reply(200, "a\xffb"), result{ok: true, status: 200, body: "a\ufffdb"}},
		"中斷": {func(w http.ResponseWriter, _ *http.Request) {
			w.Header().Set("Content-Length", "1000")
			_, _ = io.WriteString(w, "partial")
			_ = http.NewResponseController(w).Flush()
			panic(http.ErrAbortHandler)
		}, result{err: "Webhook 回應未完整即中斷連線"}},
		"升級": {func(w http.ResponseWriter, _ *http.Request) {
			w.Header().Set("Connection", "Upgrade")
			w.Header().Set("Upgrade", "webhook-test")
			w.WriteHeader(101)
		}, result{status: 101, err: "Webhook 目標回應 HTTP 101 Upgrade；不支援協定升級"}},
	} {
		if got := sender(newNetwork(t, c.h)).send(t.Context(), testMessage("https://example.com/"), 2*time.Second); got != c.want {
			t.Errorf("%s 得到 %+v，應為 %+v", name, got, c.want)
		}
	}
	n := newNetwork(t, nil)
	if got := sender(n).send(t.Context(), testMessage("https://missing.test/"), time.Second); got != (result{err: "無法解析 Webhook 目標主機名"}) {
		t.Errorf("%+v", got)
	}
}

// 一直慢慢送內容的對方不能拖過期限，否則會超過租約而重複投遞。回應轉址後也要立刻放開連線。
func TestSlowReceiversAreCutOff(t *testing.T) {
	for _, status := range []int{200, 307} {
		closed := make(chan struct{})
		n := newNetwork(t, func(w http.ResponseWriter, r *http.Request) {
			defer close(closed)
			w.WriteHeader(status)
			for r.Context().Err() == nil {
				_, _ = io.WriteString(w, "drip")
				_ = http.NewResponseController(w).Flush()
				time.Sleep(20 * time.Millisecond)
			}
		})
		start := time.Now()
		r := sender(n).send(t.Context(), testMessage("https://example.com/"), 300*time.Millisecond)
		if status == 200 && r != (result{err: "Webhook 投遞逾時（300ms）"}) || status == 307 && !r.blocked {
			t.Errorf("%d 得到 %+v", status, r)
		}
		if took := time.Since(start); took > 2*time.Second {
			t.Errorf("%d 花了 %v", status, took)
		}
		select {
		case <-closed:
		case <-time.After(3 * time.Second):
			t.Errorf("%d 沒有放開連線", status)
		}
	}
}
