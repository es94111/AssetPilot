package push

import (
	"context"
	"errors"
	"io"
	"net/http"
	"net/netip"
	"strings"
	"testing"
	"testing/synctest"
	"time"
)

// INT-06：網域有任何一個位址在內網就不連線，否則直接連到檢查過的位址。
// 位址清單與實際連線時的第二次檢查由 webhooks 的測試核對。
func TestConnectsOnlyToCheckedAddresses(t *testing.T) {
	for _, c := range []struct {
		addresses []string
		connected string
	}{
		{[]string{"8.8.8.8"}, "8.8.8.8"},
		{[]string{"2606:4700::1"}, "2606:4700::1"},
		{[]string{"2606:4700::1", "8.8.8.8"}, "8.8.8.8"}, // 先挑 IPv4
		{[]string{"127.0.0.1"}, ""},
		{[]string{"8.8.8.8", "10.0.0.1"}, ""},
		{[]string{"::ffff:169.254.169.254"}, ""},
		{nil, ""},
	} {
		to, asked, connected := &service{}, "", ""
		s := New(deps(nil, nil))
		s.resolve = func(_ context.Context, host string, _ time.Duration) (out []netip.Addr) {
			asked = host
			for _, a := range c.addresses {
				out = append(out, netip.MustParseAddr(a))
			}
			return out
		}
		s.connect = func(addr netip.Addr) http.RoundTripper { connected = addr.String(); return to }
		err := s.send(t.Context(), testKeys, device1("x"), []byte("x"))
		if asked != "fcm.googleapis.com" || connected != c.connected || (err == nil) != (c.connected != "") || (err != nil) != (to.count() == 0) {
			t.Errorf("%v：查詢 %s，連到 %q，錯誤 %v", c.addresses, asked, connected, err)
		}
	}
}

func TestSendErrors(t *testing.T) {
	to := &service{}
	s := replica(nil, to, nil)
	try := func() error { return s.send(t.Context(), testKeys, device1("secret-token"), []byte("x")) }
	// 轉址不跟隨，和其他非 2xx 一樣算失敗。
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
		t.Errorf("得到 %v", err)
	}
	to.answer = func(m message) (int, error) { return 0, errors.New("POST " + m.url + " " + m.authorization) }
	if err := try(); err == nil || strings.Contains(err.Error(), "secret-token") || strings.Contains(err.Error(), "vapid") {
		t.Error("連線錯誤帶出了推播端點或簽章")
	}
	sent := to.count()
	err := s.send(t.Context(), testKeys, subscription{"https://evil.test/secret-token", validKey, validAuth}, nil)
	if err == nil || strings.Contains(err.Error(), "secret") || to.count() != sent {
		t.Errorf("資料庫裡不支援的端點也不能連線：%v", err)
	}
}

func TestPushRejectsNonASCIIServiceBeforeLookup(t *testing.T) {
	s := replica(nil, &service{}, nil)
	s.resolve = func(context.Context, string, time.Duration) []netip.Addr {
		t.Fatal("不支援的網域不應查詢位址")
		return nil
	}
	for _, host := range []string{"測試.push.apple.com", "%E6%B8%AC%E8%A9%A6.notify.windows.com"} {
		endpoint := "https://" + host + "/send"
		if _, err := parseEndpoint(endpoint); err == nil {
			t.Errorf("不應接受 %s", host)
		}
		if err := s.post(t.Context(), testKeys, endpoint, nil); err == nil {
			t.Error("資料庫裡的端點也必須重新檢查")
		}
	}
}

type upgrade struct{ read, closed bool }

func (u *upgrade) RoundTrip(*http.Request) (*http.Response, error) {
	return &http.Response{StatusCode: http.StatusSwitchingProtocols, Body: u}, nil
}

func (u *upgrade) Read([]byte) (int, error) { u.read = true; return 0, io.EOF }
func (u *upgrade) Close() error             { u.closed = true; return nil }

func TestPushRejectsProtocolUpgrade(t *testing.T) {
	u := &upgrade{}
	err := replica(nil, u, nil).send(t.Context(), testKeys, device1("x"), []byte("x"))
	if !errors.Is(err, statusError(http.StatusSwitchingProtocols)) || u.read || !u.closed {
		t.Errorf("回應 101 後應直接關閉連線，得到 %v，讀取 %v，關閉 %v", err, u.read, u.closed)
	}
}

type slow struct{ body bool }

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
			s, start := replica(nil, slow{body}, nil), time.Now()
			err := s.send(t.Context(), testKeys, device1("x"), []byte("x"))
			if err == nil || err.Error() != "Web Push request exceeded 10000ms absolute deadline" || time.Since(start) != sendTimeout {
				t.Errorf("%v 後得到 %v", time.Since(start), err)
			}
		})
	}
}
