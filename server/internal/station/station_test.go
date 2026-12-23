package station

import (
	"bufio"
	"context"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
)

const clock = 1_798_000_000_000

func environment(home string) map[string]string {
	return map[string]string{
		"HOME": home, "ENV_PATH": filepath.Join(home, ".env"), "PARITY_LOG": database,
		"DATABASE_URL":  "postgresql://postgres:x@127.0.0.1:5000/" + database,
		"PARITY_BRIDGE": filepath.Join(home, "bridge.sock"), "PARITY_ISSUANCE_NOW": strconv.Itoa(clock),
	}
}

func TestOnlyStartsInsideTheHarness(t *testing.T) {
	home := t.TempDir()
	if _, err := New(config.FromMap(environment(home)), io.Discard); err != nil {
		t.Fatal(err)
	}
	for name, value := range map[string]string{
		"HOME": "", "ENV_PATH": "/app/.env", "PARITY_LOG": "parity_a_test", "PARITY_ISSUANCE_NOW": "",
		"PARITY_BRIDGE": "/tmp/other.sock",
		"DATABASE_URL":  "postgresql://postgres:x@db.example.test:5432/" + database,
	} {
		env := environment(home)
		env[name] = value
		if _, err := New(config.FromMap(env), io.Discard); err == nil {
			t.Errorf("%s=%q 應拒絕啟動", name, value)
		}
	}
	for _, dsn := range []string{"postgresql://127.0.0.1:5000/assetpilot", "postgresql://127.0.0.1:5000/" + database + "?host=db.example.test"} {
		env := environment(home)
		env["DATABASE_URL"] = dsn
		if _, err := New(config.FromMap(env), io.Discard); err == nil {
			t.Errorf("%s 應拒絕啟動", dsn)
		}
	}
}

func TestClockAndIdentifiers(t *testing.T) {
	var ids strings.Builder
	env := environment(t.TempDir())
	env["PARITY_NOW"] = strconv.Itoa(clock + 5) // admin 組的時鐘優先
	s, err := New(config.FromMap(env), &ids)
	if err != nil {
		t.Fatal(err)
	}
	if got := s.Now().UnixMilli(); got != clock+5 || !s.Now().Equal(s.Now()) {
		t.Errorf("時鐘是 %d", got)
	}
	s.Issued("a")
	s.Issued("b")
	if ids.String() != "a\nb\n" {
		t.Errorf("識別碼紀錄 %q", ids.String())
	}
}

// simulate 啟動一個載入 offline.mjs 的 Node，和 twins.mjs 的右站使用同一套替身。
func simulate(t *testing.T, extra map[string]string) (client *http.Client, calls func() string) {
	t.Helper()
	home, err := os.MkdirTemp("", "ap-station-") // t.TempDir 的路徑太長，Unix socket 放不下
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = os.RemoveAll(home) })
	env := environment(home)
	s, err := New(config.FromMap(env), io.Discard)
	if err != nil {
		t.Fatal(err)
	}
	cmd := exec.CommandContext(t.Context(), "node", "--import", "./testdata/parity/offline.mjs",
		"--eval", "setInterval(() => {}, 1000); console.log('ready')")
	cmd.Dir = filepath.Join("..", "..")
	cmd.Env = []string{"PATH=" + os.Getenv("PATH")}
	for name, value := range env {
		cmd.Env = append(cmd.Env, name+"="+value)
	}
	for name, value := range extra {
		cmd.Env = append(cmd.Env, name+"="+value)
	}
	cmd.Stderr = os.Stderr
	out, err := cmd.StdoutPipe()
	if err != nil {
		t.Fatal(err)
	}
	if err := cmd.Start(); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = cmd.Process.Kill(); _ = cmd.Wait() })
	if line, err := bufio.NewReader(out).ReadString('\n'); err != nil || line != "ready\n" {
		t.Fatalf("模擬服務沒有啟動：%q %v", line, err)
	}
	return &http.Client{Transport: s.Transport(), Timeout: 10 * time.Second}, func() string {
		b, err := os.ReadFile(s.calls)
		if err != nil {
			t.Fatal(err)
		}
		return strings.ReplaceAll(strings.TrimSpace(string(b)), "\n", ",")
	}
}

type outgoing struct {
	method, url, body string
	header            map[string]string
	status            int // 0 表示要被擋下
	contains          string
}

// 每一種替身都從 Go 走一次，確認標頭、本文和狀態碼沒有在中間變掉。
func TestSharedFixtures(t *testing.T) {
	const png = "\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR\x00\x00\x00\x01\x00\x00\x00\x01\x08\x04\x00\x00\x00\xb5\x1c\x0c\x02" +
		"\x00\x00\x00\x0bIDATx\xdacd\xf8\x0f\x00\x01\x05\x01\x01'\x18\xe3f\x00\x00\x00\x00IEND\xaeB`\x82"
	unlisted := outgoing{method: "GET", url: "https://unlisted.example.test/private-token"}
	for _, tc := range []struct {
		name  string
		env   map[string]string
		send  []outgoing
		calls string
	}{
		{"invoices", nil, []outgoing{
			{"POST", "https://mdata-mcp.invos.com.tw/invoice/mcp", `{"id":1,"method":"initialize","params":{"protocolVersion":"v"}}`,
				map[string]string{"Authorization": "Bearer inv_fixture_token"}, 200, `"protocolVersion":"v"`},
			{"POST", "https://mdata-mcp.invos.com.tw/invoice/mcp", `{}`, map[string]string{"Authorization": "Bearer other"}, 0, ""},
			unlisted,
		}, "ready,unexpected,refused POST mdata-mcp.invos.com.tw,unexpected,refused GET unlisted.example.test"},
		{"market", map[string]string{"PARITY_MARKET": "1"}, []outgoing{
			{"GET", "https://v6.exchangerate-api.com/v6/free/latest/TWD", "", nil, 200, `"USD":0.03125`}, unlisted,
		}, "ready,market-fx,unexpected,refused GET unlisted.example.test"},
		{"providers", map[string]string{"PARITY_JWKS": `{"keys":[]}`, "CLOUDFLARE_TURNSTILE_SECRET_KEY": "k"}, []outgoing{
			{"GET", "https://identity.example.test/keys", "", nil, 200, `{"keys":[]}`},
			{"POST", "https://challenges.cloudflare.com/turnstile/v0/siteverify", "secret=k&response=local-google-owner",
				map[string]string{"Content-Type": "application/x-www-form-urlencoded"}, 200, `"success":true`},
			unlisted,
		}, "ready,jwks,local-google-owner,unexpected,refused GET unlisted.example.test"},
		{"push", map[string]string{"PARITY_PUSH": "1"}, []outgoing{
			{"POST", "https://updates.push.services.mozilla.com/wpush/v2/parity-local", "payload",
				map[string]string{"Content-Encoding": "aes128gcm", "Authorization": "vapid t=x"}, 201, ""},
			unlisted,
		}, "ready,push,unexpected,refused GET unlisted.example.test"},
		{"recognition", map[string]string{"PARITY_RECOGNITION": "1", "RECEIPT_OCR_ENDPOINT": "https://recognizer.example.test/receipt"}, []outgoing{
			{"POST", "https://recognizer.example.test/v1/chat/completions", `{"model":"local-test"}`,
				map[string]string{"Authorization": "Bearer x"}, 200, "測試商店"},
			{"POST", "https://recognizer.example.test/receipt", png, map[string]string{"X-Image-Mime-Type": "image/png"}, 200, `"amount":75`},
			unlisted,
		}, "ready,notice,receipt,unexpected,refused GET unlisted.example.test"},
		{"storage", map[string]string{"PARITY_STORAGE": "1"}, []outgoing{
			{"GET", "https://s3.eu-central-1.s4.mega.io/parity-storage/downloads/app-version.json", "",
				map[string]string{"Authorization": "AWS4-HMAC-SHA256 x"}, 200, `"version":"1.2.3"`},
			{"PUT", "https://s3.eu-central-1.s4.mega.io/parity-storage/test-archives/assetpilot-backup-1.apb", "APB1" + strings.Repeat("x", 60),
				map[string]string{"Authorization": "AWS4-HMAC-SHA256 x", "Content-Type": "application/octet-stream"}, 200, ""},
			unlisted,
		}, "ready,manifest,archive,unexpected,refused GET unlisted.example.test"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			t.Parallel()
			client, calls := simulate(t, tc.env)
			for _, o := range tc.send {
				req, err := http.NewRequestWithContext(t.Context(), o.method, o.url, strings.NewReader(o.body))
				if err != nil {
					t.Fatal(err)
				}
				for name, value := range o.header {
					req.Header.Set(name, value)
				}
				res, err := client.Do(req)
				if o.status == 0 {
					if err == nil {
						_ = res.Body.Close()
						t.Errorf("%s 應該被擋下", o.url)
					} else if !strings.Contains(err.Error(), "沒有模擬這個外部請求："+o.method+" "+req.URL.Host) {
						t.Errorf("訊息看不出是哪個網址：%v", err)
					}
					continue
				}
				if err != nil {
					t.Fatal(err)
				}
				body, err := io.ReadAll(res.Body)
				_ = res.Body.Close()
				if err != nil || res.StatusCode != o.status || !strings.Contains(string(body), o.contains) {
					t.Errorf("%s %s 得到 %d %q (%v)", o.method, o.url, res.StatusCode, body, err)
				}
			}
			if got := calls(); got != tc.calls {
				t.Errorf("呼叫紀錄 %s\n應為 %s", got, tc.calls)
			}
		})
	}
}

func TestDirectConnections(t *testing.T) {
	home := t.TempDir()
	s, err := New(config.FromMap(environment(home)), io.Discard)
	if err != nil {
		t.Fatal(err)
	}
	local := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(http.StatusTeapot) }))
	defer local.Close()
	for name, transport := range map[string]http.RoundTripper{"Transport": s.Transport(), "Dial": &http.Transport{DialContext: s.Dial}} {
		res, err := (&http.Client{Transport: transport}).Get(local.URL)
		if err != nil {
			t.Fatalf("%s 應可連到本機服務：%v", name, err)
		}
		_ = res.Body.Close()
		if res.StatusCode != http.StatusTeapot {
			t.Errorf("%s 得到 %d", name, res.StatusCode)
		}
	}
	ctx, cancel := context.WithTimeout(t.Context(), 5*time.Second)
	defer cancel()
	for _, address := range []string{"clock.example.test:123", "192.0.2.1:443", "localhost:80"} {
		if conn, err := s.Dial(ctx, "tcp", address); err == nil {
			_ = conn.Close()
			t.Errorf("%s 應該被擋下", address)
		}
	}
	if _, err := s.Resolver().LookupHost(ctx, "clock.example.test"); err == nil {
		t.Error("不應查詢網域名稱")
	}
	b, err := os.ReadFile(filepath.Join(home, database+".calls"))
	if err != nil || !strings.HasPrefix(string(b), "unexpected direct tcp clock.example.test\nunexpected direct tcp 192.0.2.1\nunexpected direct tcp localhost\nunexpected dns lookup\n") {
		t.Errorf("被擋下的連線紀錄：%q (%v)", b, err)
	}
	if _, err := (&net.Dialer{Resolver: s.Resolver()}).DialContext(ctx, "udp", "clock.example.test:123"); err == nil {
		t.Error("UDP 也不應連到外網")
	}
}

// issued.mjs 與 go-station.mjs 的測試由這裡啟動，ap check 和 CI 才會一起執行。
func TestHarnessScripts(t *testing.T) {
	cmd := exec.CommandContext(t.Context(), "node", "--test", "testdata/parity/go-station.test.mjs")
	cmd.Dir = filepath.Join("..", "..")
	if out, err := cmd.CombinedOutput(); err != nil {
		t.Fatalf("%v\n%s", err, out)
	}
}
