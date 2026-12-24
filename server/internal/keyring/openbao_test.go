package keyring

import (
	"bytes"
	"encoding/json/v2"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const baoToken = "test-token-not-real"

// fakeBao 是本機的假 OpenBao，只實作用到的四個路徑。
type fakeBao struct {
	*httptest.Server
	mu      sync.Mutex
	version int
	made    int
	roots   map[string]string // 密文 → 明文
	calls   []string
	// 設定後先攔下請求，回傳 true 代表已自行回應。
	intercept func(w http.ResponseWriter, path string) bool
}

func newBao(t *testing.T) *fakeBao {
	b := &fakeBao{version: 1, roots: map[string]string{}}
	b.Server = httptest.NewServer(b)
	t.Cleanup(b.Close)
	return b
}

func (b *fakeBao) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	path := strings.TrimSuffix(strings.TrimPrefix(r.URL.Path, "/v1/"), "/assetpilot-root-kek")
	var in struct {
		Bits       int    `json:"bits"`
		Ciphertext string `json:"ciphertext"`
	}
	raw, _ := io.ReadAll(r.Body)
	if len(raw) > 0 {
		_ = json.Unmarshal(raw, &in)
	}
	b.mu.Lock()
	b.calls = append(b.calls, path)
	intercept := b.intercept
	b.mu.Unlock()
	if intercept != nil && intercept(w, path) {
		return
	}
	b.mu.Lock()
	defer b.mu.Unlock()
	plain, known := b.roots[in.Ciphertext]
	switch {
	case r.Header.Get("X-Vault-Token") != baoToken:
		w.WriteHeader(http.StatusForbidden)
		_, _ = io.WriteString(w, `{"errors":["permission denied"]}`)
	case r.Method == http.MethodGet && path == "sys/health" && r.URL.RawQuery == "standbyok=true&perfstandbyok=true":
		_, _ = io.WriteString(w, `{"initialized":true,"sealed":false}`)
	case r.Method == http.MethodPost && path == "transit/datakey/plaintext" && in.Bits == 256:
		b.made++
		text := fmt.Sprintf("vault:v%d:key-%d", b.version, b.made)
		b.roots[text] = b64(randomKey())
		reply(w, b.roots[text], text)
	case r.Method == http.MethodPost && path == "transit/decrypt" && known:
		reply(w, plain, "")
	case r.Method == http.MethodPost && path == "transit/rewrap" && known:
		text := fmt.Sprintf("vault:v%d:%s", b.version, in.Ciphertext[strings.LastIndex(in.Ciphertext, ":")+1:])
		b.roots[text] = plain
		reply(w, "", text)
	default:
		w.WriteHeader(http.StatusBadRequest)
		_, _ = io.WriteString(w, `{"errors":["unexpected request"]}`)
	}
}

func reply(w io.Writer, plain, cipher string) {
	_ = json.MarshalWrite(w, map[string]any{"data": map[string]string{"plaintext": plain, "ciphertext": cipher}})
}

func (b *fakeBao) set(f func(http.ResponseWriter, string) bool) {
	b.mu.Lock()
	defer b.mu.Unlock()
	b.intercept, b.calls = f, nil
}

func (b *fakeBao) seen() string {
	b.mu.Lock()
	defer b.mu.Unlock()
	return strings.Join(b.calls, " ")
}

func (b *fakeBao) vars() vars {
	env := newVars().with(vars{"KEYRING_ROOT_KEK_PROVIDER": " OpenBao ", "OPENBAO_ADDR": b.URL + "//", "OPENBAO_TOKEN": baoToken})
	delete(env, "KEYRING_ROOT_KEK")
	return env
}

func wrappedRoot(t *testing.T, s *store.Store) string {
	t.Helper()
	return testdb.One[string](t, s, "SELECT root_kek_wrapped FROM keyring_control")
}

// 子測試沿用 rootKekProvider.test.ts 與 DecryptRecovery 的情境名稱。
func TestOpenBao(t *testing.T) {
	s, bao := testdb.New(t), newBao(t)
	env := bao.vars()

	t.Run("defaults to the env provider and never calls OpenBao", func(t *testing.T) {
		d := process(testdb.New(t), env.with(vars{"KEYRING_ROOT_KEK_PROVIDER": "", "KEYRING_ENABLE": ""}))
		if on, err := d.Initialize(t.Context()); on || err != nil || bao.seen() != "" {
			t.Fatalf("不應連線：%v %v %q", on, err, bao.seen())
		}
		if _, err := d.RewrapRootKEK(t.Context()); err == nil || !strings.Contains(err.Error(), "不是 openbao") {
			t.Fatalf("不應執行 rewrap：%v", err)
		}
		if st, err := d.RootKEKStatus(t.Context()); err != nil || st != (RootKEKStatus{Provider: "env", Configured: true}) {
			t.Fatalf("狀態為 %+v %v", st, err)
		}
	})
	fail := func(t *testing.T, env vars, want string) {
		t.Helper()
		d := process(s, env)
		d.timeout = 200 * time.Millisecond
		_, err := d.Initialize(t.Context())
		var provider RootKEKProviderError
		if !errors.As(err, &provider) || !strings.Contains(err.Error(), want) {
			t.Fatalf("應停止啟動並說明 %q，得到 %v", want, err)
		}
		noSecrets(t, env, err.Error())
		if d.baoRoot != nil || wrappedRoot(t, s) != "" || count(t, s, "true") != 0 {
			t.Fatal("失敗後不可留下任何金鑰")
		}
	}
	t.Run("rejects when OpenBao address or token is missing, without setting KEYRING_ROOT_KEK", func(t *testing.T) {
		// 切換來源後留下的 KEYRING_ROOT_KEK 不可被拿來代替。
		stale := vars{"KEYRING_ROOT_KEK": b64(randomKey())}
		fail(t, env.with(stale).with(vars{"OPENBAO_ADDR": " "}), "需要設定 OPENBAO_ADDR")
		fail(t, env.with(stale).with(vars{"OPENBAO_TOKEN": ""}), "需要設定 OPENBAO_TOKEN")
		fail(t, env.with(vars{"OPENBAO_TRANSIT_KEY": "../sys"}), "OPENBAO_TRANSIT_KEY 僅可包含")
		fail(t, env.with(vars{"OPENBAO_ADDR": "http://user:pass-word-1234@bad host"}), "OPENBAO_ADDR 格式錯誤")
	})
	t.Run("fails closed on network, status and format errors", func(t *testing.T) {
		defer bao.set(nil)
		fail(t, env.with(vars{"OPENBAO_ADDR": "http://127.0.0.1:1"}), "無法連線至 OpenBao：dial tcp")
		fail(t, env.with(vars{"OPENBAO_TOKEN": "wrong-token-value"}), "OpenBao 要求失敗（HTTP 403）：permission denied")
		for _, c := range []struct {
			status     int
			body, want string
		}{
			{500, `{"errors":["bad token ` + baoToken + `","second"]}`, "（HTTP 500）：bad token [已隱藏]; second"},
			{502, `<html>`, "OpenBao 回應格式錯誤（HTTP 502）"},
			{503, ``, "OpenBao 要求失敗（HTTP 503）"},
			{200, ``, "OpenBao datakey 回應缺少必要欄位"},
			{200, `{"data":{"plaintext":"` + b64(randomKey()) + `"}}`, "OpenBao datakey 回應缺少必要欄位"},
		} {
			bao.set(func(w http.ResponseWriter, _ string) bool {
				w.WriteHeader(c.status)
				_, _ = io.WriteString(w, c.body)
				return true
			})
			fail(t, env, c.want)
			if got := bao.seen(); got != "transit/datakey/plaintext" {
				t.Fatalf("和 Node 一樣不自動重試，得到 %q", got)
			}
		}
	})
	t.Run("times out while waiting for headers or body", func(t *testing.T) {
		defer bao.set(nil)
		for _, partial := range []string{"", `{"data":`} {
			release := make(chan struct{})
			bao.set(func(w http.ResponseWriter, _ string) bool {
				if partial != "" {
					_, _ = io.WriteString(w, partial)
					_ = http.NewResponseController(w).Flush()
				}
				<-release
				return true
			})
			fail(t, env, "連線 OpenBao 逾時（200ms）")
			close(release)
		}
	})
	t.Run("rejects a datakey response whose plaintext is not exactly 32 bytes, without persisting it", func(t *testing.T) {
		defer bao.set(nil)
		bao.set(func(w http.ResponseWriter, _ string) bool {
			reply(w, b64(randomKey()[:16]), "vault:v1:short")
			return true
		})
		fail(t, env, "必須恰好 32 bytes")
	})

	var log bytes.Buffer
	stale := env.with(vars{"KEYRING_ROOT_KEK": b64(randomKey())})
	first := process(s, stale)
	first.o.Log = slog.New(slog.NewTextHandler(&log, nil))
	t.Run("creates a datakey on first boot, persists only the OpenBao ciphertext, and sets KEYRING_ROOT_KEK", func(t *testing.T) {
		bao.set(nil)
		if on, err := first.Initialize(t.Context()); !on || err != nil {
			t.Fatal(on, err)
		}
		text := wrappedRoot(t, s)
		if b64(first.baoRoot) != bao.roots[text] || bao.seen() != "transit/datakey/plaintext" {
			t.Fatalf("root KEK 不是 OpenBao 產生的那一把：%q", bao.seen())
		}
		if got := testdb.One[string](t, s, "SELECT root_kek_provider || root_kek_updated_at FROM keyring_control"); got != fmt.Sprint("openbao", testNow) {
			t.Fatalf("來源與時間為 %q", got)
		}
		if !strings.Contains(log.String(), "忽略環境變數中既有的 KEYRING_ROOT_KEK") {
			t.Fatal("沒有提醒舊的設定被忽略")
		}
		noSecrets(t, stale, log.String())
		noSecrets(t, vars{"root": bao.roots[text]}, log.String()+text)
	})
	t.Run("is idempotent within the same process: a second call makes no network request", func(t *testing.T) {
		bao.set(nil)
		first.ClearCache()
		if on, err := first.Initialize(t.Context()); !on || err != nil || bao.seen() != "" {
			t.Fatalf("不應再連線：%v %v %q", on, err, bao.seen())
		}
	})
	want := active(t, first, PurposeJWT)
	recovers := func(t *testing.T) {
		t.Helper()
		bao.set(nil)
		if got := active(t, start(t, s, env), PurposeJWT); !bytes.Equal(got.Secret, want.Secret) || bao.seen() != "transit/decrypt" {
			t.Fatalf("重新啟動後金鑰不同，或多做了請求：%q", bao.seen())
		}
	}
	t.Run("recovers the exact stored plaintext via decrypt on a subsequent boot, never creating a new datakey", recovers)
	t.Run("rewrapStoredRootKek upgrades the stored ciphertext to the latest Transit key version", func(t *testing.T) {
		before := wrappedRoot(t, s)
		if r, err := first.RewrapRootKEK(t.Context()); err != nil || r.Rewrapped || r.Message != "已是 OpenBao 最新金鑰版本，無需更新" || wrappedRoot(t, s) != before {
			t.Fatalf("已是最新時不應更新：%+v %v", r, err)
		}
		bao.version = 2
		if r, err := first.RewrapRootKEK(t.Context()); err != nil || !r.Rewrapped || !strings.HasPrefix(wrappedRoot(t, s), "vault:v2:") {
			t.Fatalf("沒有更新：%+v %v", r, err)
		}
		recovers(t)
		bao.set(func(w http.ResponseWriter, _ string) bool { // 等待回應時，另一個程序先更新了
			testdb.Exec(t, s, "UPDATE keyring_control SET root_kek_wrapped = root_kek_wrapped || '-other'")
			reply(w, "", "vault:v3:late")
			return true
		})
		defer bao.set(nil)
		if _, err := first.RewrapRootKEK(t.Context()); err == nil || !strings.Contains(err.Error(), "已被其他程序同時更新") {
			t.Fatalf("不可覆蓋別人的更新：%v", err)
		}
		testdb.Exec(t, s, "UPDATE keyring_control SET root_kek_wrapped = replace(root_kek_wrapped, '-other', '')")
	})
	t.Run("getRootKekProviderStatus and testOpenBaoConnection reflect configuration without mutating anything", func(t *testing.T) {
		bao.set(nil)
		st, err := first.RootKEKStatus(t.Context())
		if err != nil || st != (RootKEKStatus{Provider: "openbao", Configured: true, Wrapped: true, UpdatedAt: testNow}) {
			t.Fatalf("狀態為 %+v %v", st, err)
		}
		if err := first.TestOpenBao(t.Context()); err != nil || bao.seen() != "sys/health" {
			t.Fatalf("連線測試：%v %q", err, bao.seen())
		}
	})
	t.Run("搬遷匯入保留 OpenBao 密文", func(t *testing.T) {
		d := process(s, env)
		kept, err := d.PreserveRootKEK(t.Context())
		if err != nil || kept == nil {
			t.Fatal(err)
		}
		testdb.Exec(t, s, "UPDATE keyring_control SET root_kek_wrapped = '', enabled = 0") // 還原會清掉密文
		if _, err := d.CreateFreshKeyring(t.Context(), nil); err == nil {
			t.Fatal("沒有密文時不可建立，否則重新啟動後解不開")
		}
		if _, err := d.CreateFreshKeyring(t.Context(), kept); err != nil {
			t.Fatal(err)
		}
		if got := active(t, start(t, s, env), PurposeJWT); !bytes.Equal(got.Secret, active(t, d, PurposeJWT).Secret) || bytes.Equal(got.Secret, want.Secret) {
			t.Fatal("重新啟動後讀到的不是新金鑰")
		}
	})
}

// 既有金鑰由環境變數的 root KEK 包裝時，切換成 OpenBao 不可自動產生新的頂替。
func TestOpenBaoRefusesReplacement(t *testing.T) {
	for _, enable := range []string{"true", ""} {
		s, bao := testdb.New(t), newBao(t)
		env := newVars().with(vars{"KEYRING_ENABLE": enable})
		if _, err := process(s, env).Initialize(t.Context()); err != nil {
			t.Fatal(err)
		}
		if _, err := process(s, bao.vars()).Initialize(t.Context()); err == nil || !strings.Contains(err.Error(), "不會自動產生新的") {
			t.Fatalf("應停止啟動：%v", err)
		}
		if bao.seen() != "" || wrappedRoot(t, s) != "" || count(t, s, "true") != 2 {
			t.Fatal("不可留下新的 root KEK 或金鑰")
		}
		if _, err := process(s, env).Initialize(t.Context()); err != nil {
			t.Fatalf("改回原設定後應能啟動：%v", err)
		}
	}
}

// 對應 rootKekProviderRaceRecovery：等 20 個程序都拿到自己的 datakey 才一起放行。
func TestOpenBaoRace(t *testing.T) {
	s, bao := testdb.NewSize(t, testdb.Workers), newBao(t)
	testdb.Warm(t, s, testdb.Workers)
	var all sync.WaitGroup
	all.Add(testdb.Workers)
	bao.set(func(_ http.ResponseWriter, path string) bool {
		if path == "transit/datakey/plaintext" {
			all.Done()
			all.Wait()
		}
		return false
	})
	env := bao.vars()
	ring := make([]*DB, testdb.Workers)
	testdb.Together(testdb.Workers, func(i int) {
		ring[i] = process(s, env)
		if on, err := ring[i].Initialize(t.Context()); !on || err != nil {
			t.Errorf("第 %d 個程序：%v %v", i, on, err)
		}
	})
	if bao.made != testdb.Workers || strings.Count(bao.seen(), "transit/decrypt") != testdb.Workers-1 {
		t.Fatalf("沒有重現同時建立：%d 把", bao.made)
	}
	want := bao.roots[wrappedRoot(t, s)]
	for _, d := range ring {
		if b64(d.baoRoot) != want {
			t.Fatal("各程序的 root KEK 不同")
		}
	}
	if n := count(t, s, "status = 'active'"); n != 2 {
		t.Fatalf("應有 2 把用途金鑰，得到 %d", n)
	}
}
