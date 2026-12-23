package push

import (
	"context"
	"errors"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"net/netip"
	"strings"
	"testing"
	"testing/synctest"
	"time"
)

func TestInternalAddresses(t *testing.T) {
	for _, ip := range []string{
		"127.0.0.1", "0.0.0.0", "10.1.2.3", "172.16.0.1", "172.31.255.255", "192.168.1.1", "169.254.169.254", "100.64.0.1", "192.0.0.1", "192.0.2.1",
		"198.18.0.1", "198.19.255.255", "198.51.100.1", "203.0.113.1", "224.0.0.1", "240.0.0.1", "255.255.255.255", "::", "::1", "fe80::1", "fc00::1", "fd12::1",
		"ff02::1", "fec0::1", "100::1", "::ffff:127.0.0.1", "::ffff:10.0.0.1", "::ffff:169.254.169.254", "64:ff9b::7f00:1", "64:ff9b::a00:1", "64:ff9b:1::1",
		"2001::1", "2001:db8::1", "2002:7f00:1::", "3fff::1", "fe80::1%eth0", "2606:4700::1%eth0",
	} {
		if !internal(netip.MustParseAddr(ip)) {
			t.Errorf("%s 應視為內部位址", ip)
		}
	}
	for _, ip := range []string{"8.8.8.8", "142.250.1.1", "172.15.0.1", "172.32.0.1", "100.128.0.1", "::ffff:8.8.8.8", "64:ff9b::808:808", "2606:4700::1", "2a00:1450::1", "2001:4860::1"} {
		if internal(netip.MustParseAddr(ip)) {
			t.Errorf("%s 是公開位址", ip)
		}
	}
	if !internal(netip.Addr{}) {
		t.Error("沒有位址時應拒絕")
	}
}

// remote 啟動本機的假推播服務。用戶端以為連到 addresses，實際由撥號函式轉到本機。
func remote(t *testing.T, h http.HandlerFunc, addresses ...string) (client *http.Client, dialed *[]string) {
	t.Helper()
	srv := httptest.NewTLSServer(h)
	t.Cleanup(srv.Close)
	base := srv.Client().Transport.(*http.Transport).Clone()
	dialed = new([]string)
	base.DialContext = func(ctx context.Context, network, address string) (net.Conn, error) {
		*dialed = append(*dialed, address)
		if strings.HasPrefix(address, "9.9.9.9:") {
			return nil, errors.New("connection refused")
		}
		return new(net.Dialer).DialContext(ctx, network, srv.Listener.Addr().String())
	}
	client, err := newClient(&http.Client{Transport: base}, func(context.Context, string, string) ([]netip.Addr, error) {
		var out []netip.Addr
		for _, a := range addresses {
			out = append(out, netip.MustParseAddr(a))
		}
		return out, nil
	})
	if err != nil {
		t.Fatal(err)
	}
	return client, dialed
}

func post(t *testing.T, client *http.Client) (int, error) {
	t.Helper()
	req, err := http.NewRequestWithContext(t.Context(), http.MethodPost, "https://example.com/secret-path", strings.NewReader("x"))
	if err != nil {
		t.Fatal(err)
	}
	res, err := client.Do(req)
	if err != nil {
		return 0, err
	}
	_, _ = io.Copy(io.Discard, res.Body)
	return res.StatusCode, res.Body.Close()
}

// INT-06：網域有任何一個位址在內網就不連線，否則直接連到檢查過的位址。
func TestConnectsOnlyToCheckedAddresses(t *testing.T) {
	ok := func(w http.ResponseWriter, r *http.Request) {
		if r.Host != "example.com" || r.TLS.ServerName != "example.com" || r.ProtoMajor != 1 {
			t.Errorf("主機名稱應維持原樣：%s %s %s", r.Host, r.TLS.ServerName, r.Proto)
		}
		w.WriteHeader(http.StatusCreated)
	}
	for _, c := range []struct {
		addresses []string
		dialed    string
	}{
		{[]string{"8.8.8.8"}, "8.8.8.8:443"},
		{[]string{"2606:4700::1", "8.8.8.8"}, "8.8.8.8:443"}, // 先試 IPv4
		{[]string{"9.9.9.9", "8.8.8.8"}, "9.9.9.9:443,8.8.8.8:443"},
		{[]string{"127.0.0.1"}, ""},
		{[]string{"8.8.8.8", "10.0.0.1"}, ""},
		{[]string{"::ffff:169.254.169.254"}, ""},
		{nil, ""},
	} {
		client, dialed := remote(t, ok, c.addresses...)
		status, err := post(t, client)
		if got := strings.Join(*dialed, ","); got != c.dialed || (err == nil) != (c.dialed != "") || (err == nil && status != 201) {
			t.Errorf("%v 連到 %q，狀態碼 %d，錯誤 %v", c.addresses, got, status, err)
		}
	}
}

func TestDoesNotFollowRedirects(t *testing.T) {
	hits := 0
	client, _ := remote(t, func(w http.ResponseWriter, _ *http.Request) {
		hits++
		w.Header().Set("Location", "https://example.com/other")
		w.WriteHeader(http.StatusTemporaryRedirect)
	}, "8.8.8.8")
	if status, err := post(t, client); err != nil || status != 307 || hits != 1 {
		t.Errorf("狀態碼 %d，送出 %d 次：%v", status, hits, err)
	}
}

type wrapped struct{ http.RoundTripper }

func TestRefusesUnknownTransport(t *testing.T) {
	for _, transport := range []http.RoundTripper{nil, wrapped{http.DefaultTransport}} {
		if _, err := newClient(&http.Client{Transport: transport}, nil); err == nil {
			t.Errorf("%T 無法檢查位址，應拒絕", transport)
		}
	}
}

func TestSendErrors(t *testing.T) {
	to := &service{}
	s := New(deps(nil, to, nil))
	try := func() error { return s.send(t.Context(), testKeys, device1("secret-token"), []byte("x")) }
	for status, gone := range map[int]bool{404: true, 410: true, 400: false, 401: false, 403: false, 429: false, 500: false, 301: false} {
		to.reply(status, nil)
		if err := try(); err == nil || err.Error() != "Received unexpected push service response" || expired(err) != gone {
			t.Errorf("%d 得到 %v，視為失效 %v", status, err, expired(err))
		}
	}
	for _, status := range []int{200, 201, 202, 204} {
		to.reply(status, nil)
		if err := try(); err != nil {
			t.Errorf("%d 應視為成功：%v", status, err)
		}
	}
	to.reply(0, errors.New("connection refused"))
	if err := try(); err == nil || err.Error() != "connection refused" {
		t.Errorf("錯誤不能帶出端點：%v", err)
	}
	if err := s.send(t.Context(), testKeys, subscription{"https://evil.test/x", validKey, validAuth}, nil); err == nil || to.count() != 13 {
		t.Errorf("資料庫裡不支援的端點也不能連線：%v，送出 %d 次", err, to.count())
	}
}

type slow struct{ body bool }

func (slow) SimulatesNetwork() {}
func (s slow) RoundTrip(r *http.Request) (*http.Response, error) {
	if s.body { // 有開頭但永遠不結束的回應也要受期限限制
		return &http.Response{StatusCode: 201, Header: http.Header{}, Body: io.NopCloser(blocked{r.Context()}), Request: r}, nil
	}
	<-r.Context().Done()
	return nil, r.Context().Err()
}

type blocked struct{ ctx context.Context }

func (b blocked) Read([]byte) (int, error) { <-b.ctx.Done(); return 0, b.ctx.Err() }

func TestAbsoluteDeadline(t *testing.T) {
	for _, body := range []bool{false, true} {
		synctest.Test(t, func(t *testing.T) {
			s, start := New(deps(nil, slow{body}, nil)), time.Now()
			err := s.send(t.Context(), testKeys, device1("x"), []byte("x"))
			if err == nil || err.Error() != "Web Push request exceeded 10000ms absolute deadline" || time.Since(start) != sendTimeout {
				t.Errorf("%v 後得到 %v", time.Since(start), err)
			}
		})
	}
}
