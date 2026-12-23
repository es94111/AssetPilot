package objectstore

import (
	"bytes"
	"context"
	"encoding/json/v2"
	"errors"
	"io"
	"net/http"
	"net/netip"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/golden"
)

func message(err error) string {
	if err == nil {
		return ""
	}
	return err.Error()
}

func TestGoldenConfig(t *testing.T) {
	for i, c := range golden.Load[struct {
		Env       map[string]string `json:"env"`
		EnvPrefix string            `json:"envPrefix"`
		Defaults  Defaults          `json:"defaults"`
		Status    Status            `json:"status"`
		Config    struct {
			Out   Config `json:"out"`
			Error string `json:"error"`
		} `json:"config"`
		Mega   Status `json:"mega"`
		Prefix string `json:"prefix"`
		Key    string `json:"key"`
		Joined string `json:"joined"`
	}](t, "s3-config") {
		env := config.FromMap(c.Env)
		same := func(name string, got, want any) {
			a, _ := json.Marshal(got)
			b, _ := json.Marshal(want)
			if !bytes.Equal(a, b) {
				t.Errorf("第 %d 筆 %s\n得到 %s\n應為 %s", i, name, a, b)
			}
		}
		same("狀態", GetStatus(env, c.EnvPrefix, c.Defaults), c.Status)
		cfg, err := GetConfig(env, c.EnvPrefix, c.Defaults)
		if cfg != c.Config.Out || message(err) != c.Config.Error {
			t.Errorf("第 %d 筆設定：%+v %v，應為 %+v", i, cfg, err, c.Config)
		}
		same("MEGA", MegaStatus(env), c.Mega)
		same("物件名稱", JoinKey(c.Prefix, c.Key), c.Joined)
	}
}

func TestGoldenEndpoint(t *testing.T) {
	outcomes := map[string]int{}
	for i, c := range golden.Load[struct {
		Raw     string   `json:"raw"`
		Answers []string `json:"answers"`
		Error   string   `json:"error"`
		MegaRaw string   `json:"megaRaw"`
		Mega    bool     `json:"mega"`
	}](t, "s3-endpoint") {
		client := newClient(&core.Deps{HTTP: &http.Client{}})
		client.lookup = func(context.Context, string) ([]netip.Addr, error) {
			var ips []netip.Addr
			for _, a := range c.Answers {
				ips = append(ips, netip.MustParseAddr(a))
			}
			if len(ips) == 0 {
				return nil, errors.New("查不到")
			}
			return ips, nil
		}
		if got := message(client.CheckEndpoint(t.Context(), c.Raw)); got != c.Error {
			t.Errorf("第 %d 筆 %q %v：得到 %q，應為 %q", i, c.Raw, c.Answers, got, c.Error)
		}
		outcomes[c.Error]++
		if got := IsMegaEndpoint(c.MegaRaw); got != c.Mega {
			t.Errorf("IsMegaEndpoint(%q)=%v", c.MegaRaw, got)
		}
	}
	if len(outcomes) != 6 || outcomes[""] < 100 {
		t.Errorf("案例沒有涵蓋通過與五種拒絕原因：%v", outcomes)
	}
}

// fake 是測試替身，記下請求並回覆指定的內容。
type fake struct {
	sent *http.Request
	body []byte
	res  *http.Response
}

func (*fake) SimulatesNetwork() {}

func (f *fake) RoundTrip(r *http.Request) (*http.Response, error) {
	f.sent = r
	f.body, _ = io.ReadAll(r.Body)
	return f.res, nil
}

func TestGoldenRequest(t *testing.T) {
	for i, c := range golden.Load[struct {
		Now         int64  `json:"now"`
		Config      Config `json:"config"`
		Key         string `json:"key"`
		Method      string `json:"method"`
		Text        string `json:"text"`
		ContentType string `json:"contentType"`
		Reply       struct {
			Status     int               `json:"status"`
			StatusText string            `json:"statusText"`
			Body       string            `json:"body"`
			Headers    map[string]string `json:"headers"`
		} `json:"reply"`
		Sent struct {
			URL     string            `json:"url"`
			Method  string            `json:"method"`
			Headers map[string]string `json:"headers"`
		} `json:"sent"`
		Out   map[string]any `json:"out"`
		Error string         `json:"error"`
		Read  int            `json:"read"`
	}](t, "s3-request") {
		text := c.Reply.Body
		if c.Reply.Status == http.StatusNoContent || c.Reply.Status == http.StatusNotModified {
			text = ""
		}
		f := &fake{res: &http.Response{
			StatusCode: c.Reply.Status, Status: "000 " + c.Reply.StatusText, Header: http.Header{},
			Body: io.NopCloser(strings.NewReader(text)), ContentLength: int64(len(text)),
		}}
		for name, v := range c.Reply.Headers {
			f.res.Header.Set(name, v)
		}
		client := newClient(&core.Deps{HTTP: &http.Client{Transport: f}, Now: func() time.Time { return time.UnixMilli(c.Now) }})
		var out any
		var err error
		switch c.Method {
		case http.MethodPut:
			out, err = client.Put(t.Context(), c.Config, c.Key, []byte(c.Text), c.ContentType)
			if string(f.body) != c.Text {
				t.Errorf("第 %d 筆送出的內容不同", i)
			}
		case http.MethodDelete:
			err = client.Delete(t.Context(), c.Config, c.Key)
		default:
			var got Object
			got, err = client.Get(t.Context(), c.Config, c.Key)
			out = map[string]any{"contentType": got.ContentType, "text": string(got.Body)}
		}
		if f.sent.URL.String() != c.Sent.URL || f.sent.Method != c.Sent.Method {
			t.Errorf("第 %d 筆請求 %s %s\n應為 %s %s", i, f.sent.Method, f.sent.URL, c.Sent.Method, c.Sent.URL)
		}
		for name, want := range c.Sent.Headers {
			if name != "Content-Length" && f.sent.Header.Get(name) != want {
				t.Errorf("第 %d 筆標頭 %s：%q，應為 %q", i, name, f.sent.Header.Get(name), want)
			}
		}
		// Node 會把截斷的 emoji 留下一半，Go 整個拿掉。
		if want := strings.TrimSuffix(c.Error, "\uFFFD"); message(err) != want {
			t.Errorf("第 %d 筆錯誤：%q\n應為 %q", i, message(err), want)
		}
		var read *ReadError
		if errors.As(err, &read) != (c.Read != 0) || read != nil && read.Status != c.Read {
			t.Errorf("第 %d 筆錯誤型別不同：%v", i, err)
		}
		if err == nil && c.Out != nil {
			a, _ := json.Marshal(out, json.Deterministic(true))
			b, _ := json.Marshal(c.Out, json.Deterministic(true))
			var x, y map[string]any
			if json.Unmarshal(a, &x) != nil || json.Unmarshal(b, &y) != nil || len(x) != len(y) {
				t.Fatalf("第 %d 筆結果 %s，應為 %s", i, a, b)
			}
			for k, v := range y {
				if x[k] != v {
					t.Errorf("第 %d 筆 %s：%v，應為 %v", i, k, x[k], v)
				}
			}
		}
	}
}
