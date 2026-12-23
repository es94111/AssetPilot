package station

import (
	"bytes"
	"context"
	"encoding/json/v2"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"os"
	"strconv"
)

// call 是交給 bridge.mjs 的請求。內容整份包起來，Host、Content-Length 這些
// 標頭才不會被中間這段連線改掉。
type call struct {
	Method  string      `json:"method"`
	URL     string      `json:"url"`
	Headers [][2]string `json:"headers"`
	Body    []byte      `json:"body"`
}

type reply struct {
	Refused bool        `json:"refused"`
	Status  int         `json:"status"`
	Headers [][2]string `json:"headers"`
	Body    []byte      `json:"body"`
}

// Transport 把對外的 HTTP 請求交給 Node 的模擬服務。沒有列入模擬的網址一律失敗，
// 並記在該站的 .calls 檔。本機位址直接連線，和 offline.mjs 的 fetch 相同。
func (s *Station) Transport() http.RoundTripper {
	bridge := &http.Transport{DialContext: func(ctx context.Context, _, _ string) (net.Conn, error) {
		return new(net.Dialer).DialContext(ctx, "unix", s.socket)
	}}
	return &transport{bridge: bridge, local: &http.Transport{}}
}

type transport struct{ bridge, local http.RoundTripper }

// SimulatesNetwork 讓 objectstore 知道這是替身。它不會真的連到外部，所以不查網域。
func (*transport) SimulatesNetwork() {}

func (t *transport) RoundTrip(r *http.Request) (*http.Response, error) {
	if ip := net.ParseIP(r.URL.Hostname()); ip != nil && ip.IsLoopback() {
		return t.local.RoundTrip(r)
	}
	c := call{Method: r.Method, URL: r.URL.String(), Headers: [][2]string{}}
	if c.Method == "" {
		c.Method = http.MethodGet
	}
	if r.Body != nil {
		body, err := io.ReadAll(r.Body)
		if err = errors.Join(err, r.Body.Close()); err != nil {
			return nil, err
		}
		c.Body = body
	}
	for name, values := range r.Header {
		for _, v := range values {
			c.Headers = append(c.Headers, [2]string{name, v})
		}
	}
	// 標準庫在送出時才寫 Content-Length，模擬服務會檢查，所以在這裡補上。
	if r.ContentLength > 0 && r.Header.Get("Content-Length") == "" {
		c.Headers = append(c.Headers, [2]string{"Content-Length", strconv.FormatInt(r.ContentLength, 10)})
	}
	payload, err := json.Marshal(c)
	if err != nil {
		return nil, err
	}
	req, err := http.NewRequestWithContext(r.Context(), http.MethodPost, "http://bridge/", bytes.NewReader(payload))
	if err != nil {
		return nil, err
	}
	res, err := t.bridge.RoundTrip(req)
	if err != nil {
		return nil, fmt.Errorf("連不到雙站比對的模擬服務: %w", err)
	}
	var out reply
	err = json.UnmarshalRead(res.Body, &out)
	if err = errors.Join(err, res.Body.Close()); err != nil {
		return nil, fmt.Errorf("模擬服務的回應無法讀取: %w", err)
	}
	if out.Refused {
		// 只列主機名稱，路徑和參數可能帶有權杖。
		return nil, fmt.Errorf("雙站比對沒有模擬這個外部請求：%s %s", r.Method, r.URL.Host)
	}
	header := http.Header{}
	for _, h := range out.Headers {
		header.Add(h[0], h[1])
	}
	return &http.Response{
		StatusCode: out.Status, Status: strconv.Itoa(out.Status) + " " + http.StatusText(out.Status),
		Proto: "HTTP/1.1", ProtoMajor: 1, ProtoMinor: 1,
		Header: header, Body: io.NopCloser(bytes.NewReader(out.Body)), ContentLength: int64(len(out.Body)), Request: r,
	}, nil
}

// Dial 只放行本機位址。沒有經過 core.Deps.HTTP 的連線會在這裡失敗並留下紀錄，
// 而不是真的連到外網。
func (s *Station) Dial(ctx context.Context, network, address string) (net.Conn, error) {
	host, _, err := net.SplitHostPort(address)
	if ip := net.ParseIP(host); err == nil && ip != nil && ip.IsLoopback() {
		return new(net.Dialer).DialContext(ctx, network, address)
	}
	return nil, errors.Join(s.record("unexpected direct "+network+" "+host),
		fmt.Errorf("雙站比對不能直接連到 %s，對外連線要用 core.Deps.HTTP", host))
}

// Resolver 拒絕所有網域查詢，理由和 Dial 相同。
func (s *Station) Resolver() *net.Resolver {
	return &net.Resolver{PreferGo: true, Dial: func(context.Context, string, string) (net.Conn, error) {
		return nil, errors.Join(s.record("unexpected dns lookup"),
			errors.New("雙站比對不查詢網域名稱，對外連線要用 core.Deps.HTTP"))
	}}
}

func (s *Station) record(event string) error {
	f, err := os.OpenFile(s.calls, os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0o600)
	if err != nil {
		return err
	}
	_, err = f.WriteString(event + "\n")
	return errors.Join(err, f.Close())
}
