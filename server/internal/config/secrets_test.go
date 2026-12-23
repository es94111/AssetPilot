package config

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"maps"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"
)

var quiet = slog.New(slog.DiscardHandler)

var secretNames = []string{"JWT_SECRET", "API_TOKEN_ENCRYPTION_KEY", "VAPID_PUBLIC_KEY", "VAPID_PRIVATE_KEY"}

// TestMain 讓測試執行檔可以當成另一個 Go 程式啟動，用來測試多個程式同時產生金鑰。
func TestMain(m *testing.M) {
	if at := os.Getenv("CONFIG_TEST_START_AT"); at != "" {
		start, err := time.Parse(time.RFC3339Nano, at)
		if err == nil {
			time.Sleep(time.Until(start))
			var env Env
			if env, err = LoadWith(quiet, Options{GenerateSecrets: os.Getenv("CONFIG_TEST_GENERATE") == "1"}); err == nil {
				err = json.NewEncoder(os.Stdout).Encode(values(env))
			}
		}
		if err != nil {
			fmt.Fprintln(os.Stderr, err)
			os.Exit(1)
		}
		os.Exit(0)
	}
	os.Exit(m.Run())
}

func values(env Env) map[string]string {
	out := map[string]string{}
	for _, name := range secretNames {
		out[name] = env.Get(name)
	}
	return out
}

func write(t *testing.T, path, content string) {
	t.Helper()
	if err := os.WriteFile(path, []byte(content), 0o600); err != nil {
		t.Fatal(err)
	}
}

func read(t *testing.T, path string) string {
	t.Helper()
	b, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	return string(b)
}

func mode(t *testing.T, path string) os.FileMode {
	t.Helper()
	info, err := os.Stat(path)
	if err != nil {
		t.Fatal(err)
	}
	return info.Mode().Perm()
}

func testSecrets(t *testing.T) secrets {
	t.Helper()
	s, err := newSecrets()
	if err != nil {
		t.Fatal(err)
	}
	return s
}

// 讀取順序是環境變數、ENV_PATH 檔案、.generated-secrets。
func TestLoadOrder(t *testing.T) {
	path := filepath.Join(t.TempDir(), ".env")
	generated, inFile := testSecrets(t), testSecrets(t)
	write(t, generatedPath(path), updateEnvFile("", generated.pairs()))
	content := "# 註解\nJWT_SECRET=from-file\nAPI_TOKEN_ENCRYPTION_KEY=file-api\nEMPTY=from-file\n  SPACED = a=b \r\nDUP=1\nDUP=2\n=bad\nNOVALUE\n" +
		"VAPID_PUBLIC_KEY=" + inFile.vapidPublic + "\nVAPID_PRIVATE_KEY=" + generated.vapidPrivate + "\n" // 兩把不相配
	write(t, path, content)
	env, err := LoadWith(quiet, Options{Base: FromMap(map[string]string{
		"ENV_PATH": path, "JWT_SECRET": placeholderJWT, "EMPTY": "", "DUP": "from-env",
	})})
	if err != nil {
		t.Fatal(err)
	}
	for name, want := range map[string]string{
		// 環境變數填的是範例值，視同沒有設定。Node 此時採用產生的金鑰，不看檔案裡的值。
		"JWT_SECRET":               generated.jwt,
		"API_TOKEN_ENCRYPTION_KEY": "file-api",
		"VAPID_PUBLIC_KEY":         generated.vapidPublic,
		"VAPID_PRIVATE_KEY":        generated.vapidPrivate,
		"EMPTY":                    "from-file",
		"DUP":                      "from-env",
		"SPACED ":                  " a=b",
		"NOVALUE":                  "",
	} {
		if got := env.Get(name); got != want {
			t.Errorf("%s = %q，應為 %q", name, got, want)
		}
	}
	if read(t, path) != content {
		t.Error("Load 只能讀取，不可改寫 ENV_PATH")
	}
}

// 預設只讀不寫。Node 稍後才產生金鑰時會等到，一直沒有就回傳錯誤。
func TestLoadWaitsForNode(t *testing.T) {
	path := filepath.Join(t.TempDir(), "data", ".env")
	base := FromMap(map[string]string{"ENV_PATH": path})
	_, err := LoadWith(quiet, Options{Base: base, wait: 50 * time.Millisecond, waitPush: time.Millisecond})
	if err == nil || !strings.Contains(err.Error(), "JWT_SECRET") {
		t.Fatalf("缺少金鑰應回傳錯誤，得到 %v", err)
	}
	if _, err := os.Stat(filepath.Dir(path)); err == nil {
		t.Error("唯讀模式不應建立任何檔案或資料夾")
	}
	want := testSecrets(t)
	var wg sync.WaitGroup
	wg.Go(func() {
		time.Sleep(150 * time.Millisecond)
		_ = os.MkdirAll(filepath.Dir(path), 0o755)
		_, _ = getOrCreateGenerated(path)
	})
	env, err := LoadWith(quiet, Options{Base: base, wait: 10 * time.Second, waitPush: time.Second})
	wg.Wait()
	if err != nil {
		t.Fatal(err)
	}
	if got, _ := readGenerated(path); got == nil || env.Get("JWT_SECRET") != got.jwt || got.jwt == want.jwt {
		t.Error("沒有採用稍後出現的金鑰")
	}
}

// 推播是選用功能，只缺這組金鑰時照常啟動。
func TestLoadWithoutPushKeys(t *testing.T) {
	path := filepath.Join(t.TempDir(), ".env")
	base := FromMap(map[string]string{"ENV_PATH": path, "JWT_SECRET": "a", "API_TOKEN_ENCRYPTION_KEY": "b"})
	var out bytes.Buffer
	env, err := LoadWith(slog.New(slog.NewTextHandler(&out, nil)), Options{Base: base, wait: time.Minute, waitPush: time.Millisecond})
	if err != nil || env.Get("JWT_SECRET") != "a" || !strings.Contains(out.String(), "WARN") {
		t.Errorf("應啟動並提出警告，得到 %v %s", err, out.String())
	}
}

// 不完整的金鑰檔不能覆蓋，否則已加密的資料會解不開。
func TestBrokenSecretsFile(t *testing.T) {
	path := filepath.Join(t.TempDir(), ".env")
	write(t, generatedPath(path), "JWT_SECRET=only\n")
	for _, generate := range []bool{false, true} {
		_, err := LoadWith(quiet, Options{Base: FromMap(map[string]string{"ENV_PATH": path}), GenerateSecrets: generate})
		if err == nil || !strings.Contains(err.Error(), "不完整") {
			t.Errorf("generate=%v 應拒絕不完整的金鑰檔，得到 %v", generate, err)
		}
	}
	if read(t, generatedPath(path)) != "JWT_SECRET=only\n" {
		t.Error("不完整的金鑰檔被改寫")
	}
}

func TestGenerateSecrets(t *testing.T) {
	path := filepath.Join(t.TempDir(), "data", ".env")
	if err := os.Mkdir(filepath.Dir(path), 0o755); err != nil {
		t.Fatal(err)
	}
	write(t, path, "# 保留註解\nAPP_URL=https://asset.example.com\n\nJWT_SECRET="+placeholderJWT+"\n")
	o := Options{Base: FromMap(map[string]string{"ENV_PATH": path}), GenerateSecrets: true}
	env, err := LoadWith(quiet, o)
	if err != nil {
		t.Fatal(err)
	}
	got := values(env)
	if len(got["JWT_SECRET"]) != 64 || len(got["API_TOKEN_ENCRYPTION_KEY"]) != 64 || !ValidVAPIDKeyPair(got["VAPID_PUBLIC_KEY"], got["VAPID_PRIVATE_KEY"]) {
		t.Error("產生的金鑰格式錯誤")
	}
	if text := read(t, path); !strings.HasPrefix(text, "# 保留註解\nAPP_URL=https://asset.example.com\nJWT_SECRET="+got["JWT_SECRET"]+"\n") {
		t.Error("沒有保留原有內容，或沒有就地換掉範例值")
	}
	if mode(t, path) != 0o600 || mode(t, generatedPath(path)) != 0o600 {
		t.Errorf("權限應為 0600，得到 %o %o", mode(t, path), mode(t, generatedPath(path)))
	}
	for name, options := range map[string]Options{"產生模式": o, "唯讀模式": {Base: o.Base}} {
		again, err := LoadWith(quiet, options)
		if err != nil || fmt.Sprint(values(again)) != fmt.Sprint(got) {
			t.Errorf("%s重新啟動後金鑰改變：%v", name, err)
		}
	}
	entries, err := os.ReadDir(filepath.Dir(path))
	if err != nil || len(entries) != 2 {
		t.Errorf("應只留下設定檔與金鑰檔，得到 %v %v", entries, err)
	}
}

// CON-14：Go 與 Node 各四個程式同時第一次啟動，另有兩個唯讀的 Go，全部必須得到同一組金鑰。
func TestSecretsGeneratedOnceAcrossProcesses(t *testing.T) {
	path := filepath.Join(t.TempDir(), ".env")
	exe, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithTimeout(t.Context(), 6*time.Minute)
	defer cancel()
	start := time.Now().Add(1500 * time.Millisecond)
	var wg sync.WaitGroup
	results := make([]map[string]any, 10)
	for i := range results {
		var cmd *exec.Cmd
		env := []string{"PATH=" + os.Getenv("PATH"), "ENV_PATH=" + path}
		if i < 4 {
			cmd = exec.CommandContext(ctx, "node", "--experimental-transform-types", "--import", "./tests/setup/register.mjs", "tests/helpers/envSecretsWorker.ts")
			cmd.Dir = "../../.."
			env = append(env, fmt.Sprintf("ENV_SECRETS_TEST_START_AT=%d", start.UnixMilli()))
		} else {
			cmd = exec.CommandContext(ctx, exe)
			env = append(env, "CONFIG_TEST_START_AT="+start.Format(time.RFC3339Nano), "CONFIG_TEST_GENERATE="+map[bool]string{true: "1"}[i < 8])
		}
		cmd.Env = env
		wg.Go(func() {
			var stderr bytes.Buffer
			cmd.Stderr = &stderr
			out, err := cmd.Output()
			if err == nil {
				err = json.Unmarshal(out, &results[i])
			}
			if err != nil {
				t.Errorf("第 %d 個程式失敗：%v %s", i, err, stderr.String())
			}
		})
	}
	wg.Wait()
	if t.Failed() {
		return
	}
	want := parseEnvFile(read(t, path))
	stored := parseEnvFile(read(t, generatedPath(path)))
	for _, name := range secretNames {
		if want[name] == "" || want[name] != stored[name] {
			t.Errorf("ENV_PATH 與金鑰檔的 %s 不同", name)
		}
	}
	for i, got := range results {
		if i < 4 {
			if got["publicKey"] != want["VAPID_PUBLIC_KEY"] || got["storeMatches"] != true || got["persisted"] != true {
				t.Errorf("第 %d 個 Node 程式得到不同的金鑰", i)
			}
			continue
		}
		for _, name := range secretNames {
			if got[name] != want[name] {
				t.Errorf("第 %d 個 Go 程式的 %s 不同", i, name)
			}
		}
	}
}

// 20 個工作同時產生。對照組只檢查檔案是否存在就寫入，必須重現多組金鑰。
func TestSecretsGeneratedOnce(t *testing.T) {
	generate := map[string]func(path string) (string, error){
		"unlocked": func(path string) (string, error) {
			existing, err := readGenerated(path)
			if err != nil || existing != nil {
				return "", err
			}
			time.Sleep(20 * time.Millisecond)
			s, err := newSecrets()
			if err != nil {
				return "", err
			}
			return s.jwt, replaceFile(generatedPath(path), updateEnvFile("", s.pairs()))
		},
		"locked": func(path string) (string, error) {
			env, err := LoadWith(quiet, Options{Base: FromMap(map[string]string{"ENV_PATH": path}), GenerateSecrets: true})
			return env.Get("JWT_SECRET"), err
		},
		// 即使鎖失效，硬連結仍保證只有一組成立。
		"link only": func(path string) (string, error) {
			s, err := getOrCreateGenerated(path)
			return s.jwt, err
		},
	}
	for name, fn := range generate {
		t.Run(name, func(t *testing.T) {
			path := filepath.Join(t.TempDir(), ".env")
			distinct := concurrently(t, func(int) (string, error) { return fn(path) })
			if name == "unlocked" && distinct < 2 {
				t.Error("對照組沒有重現多組金鑰")
			}
			if name != "unlocked" && distinct != 1 {
				t.Errorf("產生了 %d 組金鑰", distinct)
			}
		})
	}
}

// concurrently 讓 20 個工作同時起跑，回傳不同結果的數量。
func concurrently(t *testing.T, fn func(i int) (string, error)) int {
	t.Helper()
	var wg sync.WaitGroup
	var mu sync.Mutex
	start, seen := make(chan struct{}), map[string]bool{}
	for i := range 20 {
		wg.Go(func() {
			<-start
			v, err := fn(i)
			if err != nil {
				t.Error(err)
			}
			mu.Lock()
			defer mu.Unlock()
			seen[v] = true
		})
	}
	close(start)
	wg.Wait()
	return len(seen)
}

// 對應 tests/lib/envSecrets.test.ts 的 concurrent writeEnvVars calls preserve updates to different keys。
func TestWriteEnvVarsConcurrent(t *testing.T) {
	for _, locked := range []bool{false, true} {
		t.Run(fmt.Sprintf("locked=%v", locked), func(t *testing.T) {
			path := filepath.Join(t.TempDir(), ".env")
			s := testSecrets(t)
			write(t, path, updateEnvFile("# 保留\nKEEP=1", s.pairs()))
			env, err := LoadWith(quiet, Options{Base: FromMap(map[string]string{"ENV_PATH": path})})
			if err != nil {
				t.Fatal(err)
			}
			concurrently(t, func(i int) (string, error) {
				key := fmt.Sprintf("CONCURRENT_KEY_%d", i)
				if locked {
					return key, WriteEnvVars(env, map[string]string{key: "v"})
				}
				content, err := readEnvFile(path)
				time.Sleep(20 * time.Millisecond)
				return key, errors.Join(err, replaceFile(path, updateEnvFile(content, []pair{{key, "v"}})))
			})
			kept := strings.Count(read(t, path), "CONCURRENT_KEY_")
			if !locked {
				if kept == 20 {
					t.Error("對照組沒有重現遺失的更新")
				}
				return
			}
			if kept != 20 || env.Get("CONCURRENT_KEY_7") != "v" || env.Get("KEEP") != "1" || mode(t, path) != 0o600 {
				t.Errorf("只保留 %d 個更新，或執行中的設定沒有更新", kept)
			}
		})
	}
	if err := WriteEnvVars(FromMap(nil), map[string]string{"A": "1"}); err == nil {
		t.Error("沒有對應檔案的設定應拒絕寫入")
	}
}

// 讀不到的設定檔裡可能已經有金鑰，不能當成空白整份換掉。用資料夾代替檔案，root 執行測試時一樣讀不到。
func TestUnreadableEnvFile(t *testing.T) {
	s := testSecrets(t)
	complete := map[string]string{}
	for _, p := range s.pairs() {
		complete[p.key] = p.value
	}
	for _, generate := range []bool{false, true} {
		t.Run(fmt.Sprintf("generate=%v", generate), func(t *testing.T) {
			path := filepath.Join(t.TempDir(), ".env")
			if err := os.Mkdir(path, 0o755); err != nil {
				t.Fatal(err)
			}
			load := func(vars map[string]string) (Env, error) {
				base := maps.Clone(vars)
				base["ENV_PATH"] = path
				return LoadWith(quiet, Options{Base: FromMap(base), GenerateSecrets: generate, wait: time.Second, waitPush: time.Second})
			}
			env, err := load(complete)
			if err != nil || env.Get("JWT_SECRET") != s.jwt {
				t.Fatalf("金鑰都由環境變數提供時應照常啟動：%v", err)
			}
			if err := WriteEnvVars(env, map[string]string{"SMTP_HOST": "x"}); err == nil || env.Get("SMTP_HOST") != "" {
				t.Errorf("寫不進檔案時不應回報成功：%v", err)
			}
			if _, err := load(map[string]string{}); err == nil || !strings.Contains(err.Error(), "讀不到設定檔") {
				t.Errorf("缺少金鑰時應停止啟動並說明原因：%v", err)
			}
			noPush := map[string]string{"JWT_SECRET": s.jwt, "API_TOKEN_ENCRYPTION_KEY": s.api}
			if env, err := load(noPush); err != nil || env.Get("VAPID_PUBLIC_KEY") != "" {
				t.Errorf("只缺推播金鑰時應照常啟動，而且不產生新的：%v", err)
			}
			if entries, err := os.ReadDir(filepath.Dir(path)); err != nil || len(entries) != 1 {
				t.Errorf("不應留下其他檔案：%v %v", entries, err)
			}
		})
	}
}

func TestEnvLock(t *testing.T) {
	path := filepath.Join(t.TempDir(), ".env")
	lockPath := path + ".lock"
	if err := os.Mkdir(lockPath, 0o700); err != nil {
		t.Fatal(err)
	}
	ran := false
	action := func() error { ran = true; return nil }
	short := envLock{stale: defaultLock.stale, wait: 60 * time.Millisecond}
	if err := short.do(path, action); err == nil || ran {
		t.Errorf("別的程式持有鎖時應逾時，得到 %v", err)
	}
	old := time.Now().Add(-defaultLock.stale - time.Second)
	if err := os.Chtimes(lockPath, old, old); err != nil {
		t.Fatal(err)
	}
	if err := short.do(path, action); err != nil || !ran {
		t.Errorf("超過 60 秒的鎖應視為過期，得到 %v", err)
	}
	if entries, _ := os.ReadDir(filepath.Dir(path)); len(entries) != 0 {
		t.Errorf("鎖沒有清乾淨 %v", entries)
	}
	if defaultLock != (envLock{60 * time.Second, 30 * time.Second}) {
		t.Error("時限必須和 lib/envSecrets.ts 相同")
	}
}

func TestWebLoginConfig(t *testing.T) {
	encode := func(env map[string]string) string {
		b, err := json.Marshal(WebLoginConfig(FromMap(env)))
		if err != nil {
			t.Fatal(err)
		}
		return string(b)
	}
	if got := encode(map[string]string{"GOOGLE_CLIENT_SECRET": "s"}); got != `{"googleClientId":null,"googleCodeFlow":false,"turnstileSiteKey":null}` {
		t.Error(got)
	}
	if got := encode(map[string]string{"GOOGLE_CLIENT_ID": "id", "GOOGLE_CLIENT_SECRET": "s", "CLOUDFLARE_TURNSTILE_SITE_KEY": "k"}); got != `{"googleClientId":"id","googleCodeFlow":true,"turnstileSiteKey":"k"}` {
		t.Error(got)
	}
}

// 管理員在 Node 的後台改了儲存設定後，Go 不必重啟就要看到。其他設定不能在執行中改變。
func TestRuntimeSettingsFollowFile(t *testing.T) {
	path := filepath.Join(t.TempDir(), ".env")
	write := func(content string, at int64) {
		t.Helper()
		if err := os.WriteFile(path, []byte(content), 0o600); err != nil {
			t.Fatal(err)
		}
		if err := os.Chtimes(path, time.Unix(at, 0), time.Unix(at, 0)); err != nil {
			t.Fatal(err)
		}
	}
	public, private, err := NewVAPIDKeys()
	if err != nil {
		t.Fatal(err)
	}
	keys := "JWT_SECRET=first\nAPI_TOKEN_ENCRYPTION_KEY=a\nVAPID_PUBLIC_KEY=" + public + "\nVAPID_PRIVATE_KEY=" + private + "\n"
	write(keys+"MEGA_S4_BUCKET=file\nMEGA_S4_PREFIX=old\n", 1000)
	env, err := LoadWith(slog.New(slog.DiscardHandler), Options{Base: FromMap(map[string]string{"ENV_PATH": path, "MEGA_S4_BUCKET": "os"})})
	if err != nil {
		t.Fatal(err)
	}
	check := func(want map[string]string) {
		t.Helper()
		for name, value := range want {
			if got := env.Get(name); got != value {
				t.Errorf("%s 是 %q，應為 %q", name, got, value)
			}
		}
	}
	check(map[string]string{"MEGA_S4_BUCKET": "os", "MEGA_S4_PREFIX": "old", "MEGA_S4_REGION": ""})
	write(strings.Replace(keys, "first", "second", 1)+"MEGA_S4_BUCKET=file\nMEGA_S4_PREFIX=new\nMEGA_S4_REGION=g\n", 2000)
	check(map[string]string{"MEGA_S4_BUCKET": "os", "MEGA_S4_PREFIX": "new", "MEGA_S4_REGION": "g", "JWT_SECRET": "first"})
	write(keys+"MEGA_S4_BUCKET=changed\nMEGA_S4_PREFIX=new\n", 3000)
	check(map[string]string{"MEGA_S4_BUCKET": "changed", "JWT_SECRET": "first"})
	if err := WriteEnvVars(env, map[string]string{"MEGA_S4_PREFIX": "go"}); err != nil {
		t.Fatal(err)
	}
	check(map[string]string{"MEGA_S4_BUCKET": "changed", "MEGA_S4_PREFIX": "go"})
}
