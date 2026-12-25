package objectstore

import (
	"context"
	"crypto/tls"
	"errors"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"net/netip"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
)

var public = netip.MustParseAddr("8.8.8.8")

// station 啟動本機的假 S3。client 以為連到 public，實際上由 dial 轉到本機。
func station(t *testing.T, h http.HandlerFunc) (client *Client, cfg Config, dialed *[]string) {
	t.Helper()
	srv := httptest.NewTLSServer(h)
	t.Cleanup(srv.Close)
	client = newClient(&core.Deps{HTTP: srv.Client(), Now: time.Now})
	client.lookup = func(context.Context, string) ([]netip.Addr, error) { return []netip.Addr{public}, nil }
	dialed = new([]string)
	client.dial = func(ctx context.Context, network, address string) (net.Conn, error) {
		*dialed = append(*dialed, address)
		return new(net.Dialer).DialContext(ctx, network, srv.Listener.Addr().String())
	}
	// httptest 的憑證簽給 example.com。
	return client, Config{AccessKeyID: "id", SecretAccessKey: "secret", Endpoint: "https://example.com", Region: "eu-central-1", Bucket: "photos"}, dialed
}

func TestRoundTrip(t *testing.T) {
	objects := map[string][]byte{}
	client, cfg, dialed := station(t, func(w http.ResponseWriter, r *http.Request) {
		if r.Host != "example.com" || r.TLS.ServerName != "example.com" || r.ProtoMajor != 1 ||
			!strings.HasPrefix(r.Header.Get("Authorization"), "AWS4-HMAC-SHA256 ") || r.Header.Get("Idempotency-Key") != "" {
			t.Errorf("請求不正確：%s %s %v", r.Host, r.Proto, r.Header)
		}
		key := r.URL.EscapedPath()
		switch r.Method {
		case http.MethodPut:
			objects[key], _ = io.ReadAll(r.Body)
			if int64(len(objects[key])) != r.ContentLength {
				t.Errorf("Content-Length %d", r.ContentLength)
			}
			w.Header().Set("ETag", `"tag"`)
		case http.MethodGet:
			body, ok := objects[key]
			if !ok {
				w.WriteHeader(http.StatusNotFound)
				return
			}
			w.Header().Set("Content-Type", "image/png")
			_, _ = w.Write(body)
		case http.MethodDelete:
			if _, ok := objects[key]; !ok {
				w.WriteHeader(http.StatusNotFound)
			}
			delete(objects, key)
		}
	})
	up, err := client.Put(t.Context(), cfg, "a b/(1).png", []byte("photo"), "image/png")
	if err != nil || up.ETag != `"tag"` || up.ByteSize != 5 {
		t.Fatal(up, err)
	}
	if _, ok := objects["/photos/a%20b/%281%29.png"]; !ok {
		t.Error("路徑沒有照 SigV4 編碼", objects)
	}
	got, err := client.Get(t.Context(), cfg, "a b/(1).png")
	if err != nil || string(got.Body) != "photo" || got.ContentType != "image/png" {
		t.Fatal(got, err)
	}
	for range 2 { // 第二次已經不存在，仍算成功
		if err := client.Delete(t.Context(), cfg, "a b/(1).png"); err != nil {
			t.Fatal(err)
		}
	}
	var missing *ReadError
	if _, err = client.Get(t.Context(), cfg, "a b/(1).png"); !errors.As(err, &missing) || missing.Status != 404 || err.Error() != "S3 讀取失敗（HTTP 404）：Not Found" {
		t.Error(err)
	}
	if len(*dialed) == 0 || (*dialed)[0] != "8.8.8.8:443" {
		t.Errorf("沒有直接連到檢查過的 IP：%v", *dialed)
	}
}

// 檢查設定時網域指向外部，真正連線時已改指向內網。只查一次網址文字或先查再連都擋不住。
func TestRebindingIsRefused(t *testing.T) {
	client, cfg, dialed := station(t, func(http.ResponseWriter, *http.Request) { t.Error("不應連到內部位址") })
	var lookups atomic.Int64
	client.lookup = func(context.Context, string) ([]netip.Addr, error) {
		if lookups.Add(1) == 1 {
			return []netip.Addr{public}, nil
		}
		return []netip.Addr{public, netip.MustParseAddr("::ffff:169.254.169.254")}, nil
	}
	if err := client.CheckEndpoint(t.Context(), cfg.Endpoint); err != nil {
		t.Fatal(err)
	}
	if _, err := client.Get(t.Context(), cfg, "k"); err == nil || err.Error() != string(errResolvedIP) {
		t.Error(err)
	}
	for _, endpoint := range []string{"https://127.0.0.1", "https://[::1]:9000", "https://[2002:7f00:1::1]", "https://2130706433", "http://example.com"} {
		cfg.Endpoint = endpoint
		if _, err := client.Get(t.Context(), cfg, "k"); err == nil {
			t.Errorf("%s 應該拒絕", endpoint)
		}
	}
	if len(*dialed) != 0 {
		t.Errorf("不應建立連線：%v", *dialed)
	}
}

// 環境設定的 Proxy 會讓檢查的對象變成 Proxy，真正的目的地反而沒檢查。
func TestTransportKeepsChecks(t *testing.T) {
	client := newClient(&core.Deps{HTTP: &http.Client{Transport: &http.Transport{Proxy: http.ProxyFromEnvironment}}})
	built, err := client.http()
	if err != nil || built.Transport.(*http.Transport).Proxy != nil || built.Transport.(*http.Transport).DialContext == nil {
		t.Error("沒有移除 Proxy 或換掉連線方式", err)
	}
	if _, err := newClient(&core.Deps{HTTP: &http.Client{}}).http(); err != nil {
		t.Error(err)
	}
	wrapped := struct{ http.RoundTripper }{http.DefaultTransport}
	if _, err := newClient(&core.Deps{HTTP: &http.Client{Transport: wrapped}}).http(); err == nil {
		t.Error("認不得的 Transport 應該拒絕")
	}
}

// 正式的共用用戶端會使用 HTTP/2，複製出來的憑證設定也帶著 h2。這裡只會 HTTP/1.1，
// 不能告訴對方自己支援，否則連到支援 HTTP/2 的儲存服務時，照片全部上傳失敗。
func TestHTTP2Server(t *testing.T) {
	srv := httptest.NewUnstartedServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.ProtoMajor != 1 {
			t.Errorf("用了 %s", r.Proto)
		}
	}))
	srv.EnableHTTP2 = true
	srv.StartTLS()
	t.Cleanup(srv.Close)
	roots := srv.Client().Transport.(*http.Transport).TLSClientConfig.RootCAs
	shared := &http.Client{Transport: &http.Transport{TLSClientConfig: &tls.Config{RootCAs: roots, MinVersion: tls.VersionTLS12}, ForceAttemptHTTP2: true}}
	client := newClient(&core.Deps{HTTP: shared, Now: time.Now})
	client.lookup = func(context.Context, string) ([]netip.Addr, error) { return []netip.Addr{public}, nil }
	client.dial = func(ctx context.Context, network, _ string) (net.Conn, error) {
		return new(net.Dialer).DialContext(ctx, network, srv.Listener.Addr().String())
	}
	cfg := Config{AccessKeyID: "id", SecretAccessKey: "secret", Endpoint: "https://example.com", Region: "eu-central-1", Bucket: "photos"}
	if _, err := client.Put(t.Context(), cfg, "a.jpg", []byte("body"), "image/jpeg"); err != nil {
		t.Fatalf("%v：%v", err, errors.Unwrap(err))
	}
}

func TestRejectOversizedResponseBeforeReading(t *testing.T) {
	body := strings.NewReader("不應讀取")
	transport := &fake{res: &http.Response{StatusCode: http.StatusOK, ContentLength: maxResponse + 1, Body: io.NopCloser(body)}}
	client := newClient(&core.Deps{HTTP: &http.Client{Transport: transport}, Now: time.Now})
	cfg := Config{Endpoint: "https://example.com", Bucket: "photos"}
	if _, err := client.Get(t.Context(), cfg, "photo"); err == nil || err.Error() != "S3 回應內容過大，已拒絕" || body.Len() != int(body.Size()) {
		t.Errorf("已宣告超過上限，應先拒絕：%v，剩 %d 位元組", err, body.Len())
	}
}

func TestFailures(t *testing.T) {
	release := make(chan struct{})
	client, cfg, _ := station(t, func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/photos/redirect":
			http.Redirect(w, r, "https://169.254.169.254/", http.StatusFound)
		case "/photos/slow":
			_, _ = w.Write([]byte("一部分"))
			w.(http.Flusher).Flush()
			<-release
		case "/photos/large":
			w.Header().Set("Content-Length", "1073741825")
		case "/photos/cut":
			w.Header().Set("Content-Length", "10")
			_, _ = w.Write([]byte("abc"))
		}
	})
	t.Cleanup(func() { close(release) })
	client.timeout = 300 * time.Millisecond
	for key, want := range map[string]string{
		"redirect": "S3 請求被拒絕：不允許的重新導向（HTTP 302）",
		"slow":     "The operation was aborted due to timeout",
		"cut":      "fetch failed",
	} {
		if _, err := client.Get(t.Context(), cfg, key); err == nil || err.Error() != want {
			t.Errorf("%s：%v", key, err)
		}
	}
	if _, err := client.Get(t.Context(), cfg, "large"); err == nil {
		t.Error("宣告超過 1 GiB 應該拒絕")
	}
	// 另開一個用戶端，前面逾時的請求可能還在背景連線。
	lookup := client.lookup
	client = newClient(client.d)
	client.lookup, client.dial = lookup, func(context.Context, string, string) (net.Conn, error) {
		return nil, errors.New("connect 8.8.8.8 refused")
	}
	_, err := client.Get(t.Context(), cfg, "k")
	if err == nil || err.Error() != "fetch failed" || errors.Unwrap(err) == nil {
		t.Errorf("連不上時不能顯示位址，但要保留原因：%v", err)
	}
	canceled, cancel := context.WithCancel(t.Context())
	cancel()
	if _, err := client.Get(canceled, cfg, "k"); !errors.Is(err, context.Canceled) {
		t.Error(err)
	}
}

// 第一個位址連不上時改試下一個，而且只試檢查過的位址。
func TestDialTriesNextAddress(t *testing.T) {
	client, cfg, dialed := station(t, func(http.ResponseWriter, *http.Request) {})
	client.lookup = func(context.Context, string) ([]netip.Addr, error) {
		return []netip.Addr{netip.MustParseAddr("2606:4700::1111"), netip.MustParseAddr("1.1.1.1"), public}, nil
	}
	real := client.dial
	client.dial = func(ctx context.Context, network, address string) (net.Conn, error) {
		if address == "1.1.1.1:443" {
			*dialed = append(*dialed, address)
			return nil, errors.New("連不上")
		}
		return real(ctx, network, address)
	}
	if err := client.Delete(t.Context(), cfg, "k"); err != nil {
		t.Fatal(err)
	}
	if got := strings.Join(*dialed, " "); got != "1.1.1.1:443 8.8.8.8:443" {
		t.Error(got)
	}
}

func TestUploadMegaBackup(t *testing.T) {
	f := &fake{res: &http.Response{StatusCode: 200, Header: http.Header{}, Body: http.NoBody}}
	env := map[string]string{"MEGA_S4_ACCESS_KEY_ID": "id", "MEGA_S4_SECRET_ACCESS_KEY": "secret", "MEGA_S4_BUCKET": "b"}
	d := &core.Deps{HTTP: &http.Client{Transport: f}, Now: time.Now, Env: config.FromMap(env)}
	up, err := From(d).UploadMegaBackup(t.Context(), []byte("APB1"), "備份 🌕.apb")
	if err != nil || up.Key != "assetpilot/-----.apb" || f.sent.URL.String() != "https://s3.eu-central-1.s4.mega.io/b/assetpilot/-----.apb" {
		t.Errorf("%+v %v", up, err)
	}
	env["MEGA_S4_REGION"], env["MEGA_S4_BUCKET"] = "us-east-1", " "
	if _, err := From(d).UploadMegaBackup(t.Context(), nil, "x"); err == nil || err.Error() != "MEGA S4 尚未設定：MEGA_S4_BUCKET, MEGA_S4_REGION" {
		t.Error(err)
	}
}
