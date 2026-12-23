package main

import (
	"bufio"
	"context"
	"encoding/json"
	"encoding/pem"
	"fmt"
	"io"
	"log/slog"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"syscall"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// helperEnv 讓測試程式自己扮演正式程式，才能實際送出作業系統的停止訊號。
const helperEnv = "ASSETPILOT_TEST_HELPER"

func TestMain(m *testing.M) {
	switch os.Getenv(helperEnv) {
	case "serve":
		main()
	case "write":
		writeForever()
	default:
		os.Exit(m.Run())
	}
}

// helper 啟動另一個程序，並等到它印出含有 marker 的那一行。
func helper(t *testing.T, mode, marker string, env ...string) (cmd *exec.Cmd, line string) {
	t.Helper()
	cmd = exec.Command(os.Args[0])
	cmd.Env = append(os.Environ(), append(env, helperEnv+"="+mode)...)
	out, err := cmd.StdoutPipe()
	if err != nil {
		t.Fatal(err)
	}
	cmd.Stderr = os.Stderr
	if err := cmd.Start(); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = cmd.Process.Kill() })
	lines := bufio.NewScanner(out)
	for lines.Scan() {
		if strings.Contains(lines.Text(), marker) {
			line = lines.Text()
			go func() { // 繼續讀，對方才不會卡在寫紀錄
				for lines.Scan() {
				}
			}()
			return cmd, line
		}
	}
	t.Fatalf("程序沒有印出 %s", marker)
	return nil, ""
}

// settings 是能啟動伺服器的最少設定，資料庫是這個測試專用的。
func settings(t *testing.T, legacy string) map[string]string {
	t.Helper()
	public, private, err := config.NewVAPIDKeys()
	if err != nil {
		t.Fatal(err)
	}
	return map[string]string{
		"DATABASE_URL": testdb.New(t).Pool.Config().ConnString(), "LEGACY_URL": legacy,
		"ENV_PATH": filepath.Join(t.TempDir(), ".env"), "HOSTNAME": "127.0.0.1", "PORT": "0",
		"JWT_SECRET": "test-jwt-secret-not-for-production", "API_TOKEN_ENCRYPTION_KEY": strings.Repeat("0", 64),
		"VAPID_PUBLIC_KEY": public, "VAPID_PRIVATE_KEY": private,
	}
}

// FAIL-02：Go 處理到一半時收到 SIGTERM，該請求要做完，結束代碼是 0。
func TestSIGTERMFinishesActiveWrite(t *testing.T) {
	env := []string{"GO_ROUTES=public,retired"}
	for name, value := range settings(t, "http://127.0.0.1:1") {
		env = append(env, name+"="+value)
	}
	cmd, line := helper(t, "serve", "伺服器已啟動", env...)
	var started struct {
		Addr string `json:"addr"`
	}
	if err := json.Unmarshal([]byte(line), &started); err != nil {
		t.Fatal(err)
	}
	conn, err := net.Dial("tcp", started.Addr)
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = conn.Close() }()
	const body = `{"locale":"en"}`
	_, _ = fmt.Fprintf(conn, "POST /api/i18n/locale HTTP/1.1\r\nHost: a\r\nContent-Length: %d\r\n\r\n%s", len(body), body[:5])
	time.Sleep(200 * time.Millisecond) // 等伺服器開始處理
	if err := cmd.Process.Signal(syscall.SIGTERM); err != nil {
		t.Fatal(err)
	}
	for range 100 { // 等到不再接受新連線，確定已經開始關機
		c, err := net.Dial("tcp", started.Addr)
		if err != nil {
			break
		}
		_ = c.Close()
		time.Sleep(20 * time.Millisecond)
	}
	_, _ = io.WriteString(conn, body[5:])
	res, err := http.ReadResponse(bufio.NewReader(conn), nil)
	if err != nil {
		t.Fatal("進行中的請求被中斷：", err)
	}
	_ = res.Body.Close()
	if res.StatusCode != http.StatusOK || len(res.Cookies()) != 1 {
		t.Errorf("得到 %d %v", res.StatusCode, res.Header)
	}
	if err := cmd.Wait(); err != nil {
		t.Errorf("正常停止的結束代碼應為 0：%v", err)
	}
}

// writeForever 在交易裡寫入一位使用者，然後停在還沒提交的地方。
func writeForever() {
	ctx := context.Background()
	s, err := store.Open(ctx, os.Getenv("HELPER_DSN"), 1)
	if err != nil {
		panic(err)
	}
	_ = s.InTx(ctx, func(tx pgx.Tx) error {
		if _, err := tx.Exec(ctx, "INSERT INTO users (id, email, password_hash, display_name) VALUES ('half', 'half@example.test', 'disabled', 'half')"); err != nil {
			panic(err)
		}
		fmt.Println("已寫入一半")
		select {}
	})
}

// FAIL-03：寫入途中被強制終止，資料庫不能留下寫一半的資料。
func TestSIGKILLLeavesNoPartialWrite(t *testing.T) {
	s := testdb.New(t)
	cmd, _ := helper(t, "write", "已寫入一半", "HELPER_DSN="+s.Pool.Config().ConnString())
	const writing = "SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND backend_xid IS NOT NULL"
	if testdb.One[int](t, s, writing) != 1 {
		t.Fatal("終止之前應有一筆寫入中的交易")
	}
	if err := cmd.Process.Kill(); err != nil {
		t.Fatal(err)
	}
	_ = cmd.Wait()
	for range 100 {
		if testdb.One[int](t, s, writing) == 0 {
			break
		}
		time.Sleep(50 * time.Millisecond)
	}
	if testdb.One[int](t, s, writing) != 0 || testdb.One[int](t, s, "SELECT count(*) FROM users") != 0 {
		t.Error("留下了寫一半的資料")
	}
}

// SEC-09：標頭傳得很慢或太大時中斷，不會一直占用連線。
func TestServerLimitsHeaders(t *testing.T) {
	srv := newServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(http.StatusNoContent) }))
	if srv.ReadHeaderTimeout != 10*time.Second || srv.IdleTimeout == 0 {
		t.Errorf("期限 %v %v", srv.ReadHeaderTimeout, srv.IdleTimeout)
	}
	srv.ReadHeaderTimeout = 200 * time.Millisecond
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	go func() { _ = srv.Serve(listener) }()
	defer func() { _ = srv.Close() }()
	send := func(text string) string {
		conn, err := net.Dial("tcp", listener.Addr().String())
		if err != nil {
			t.Fatal(err)
		}
		defer func() { _ = conn.Close() }()
		_ = conn.SetDeadline(time.Now().Add(5 * time.Second))
		_, _ = io.WriteString(conn, text)
		b, err := io.ReadAll(conn)
		if err != nil {
			t.Errorf("連線沒有在期限內關閉：%v", err)
		}
		status, _, _ := strings.Cut(string(b), "\r\n")
		return status
	}
	if got := send("GET / HTTP/1.1\r\nHost: a\r\nX-Slow: "); strings.Contains(got, "204") {
		t.Errorf("標頭沒有傳完，得到 %q", got)
	}
	header := func(n int) string {
		return "GET / HTTP/1.1\r\nHost: a\r\nConnection: close\r\nX-Big: " + strings.Repeat("a", n) + "\r\n\r\n"
	}
	if got := send(header(15_000)); !strings.Contains(got, "204") {
		t.Errorf("15,000 位元組的標頭應通過，得到 %q", got)
	}
	if got := send(header(17_000)); !strings.Contains(got, "431") {
		t.Errorf("17,000 位元組的標頭得到 %q，Node 也是 431", got)
	}
}

func TestRunRejectsBadLegacyURL(t *testing.T) {
	for _, value := range []string{"127.0.0.1:3001", "ftp://127.0.0.1", "http://"} {
		if err := run(t.Context(), config.FromMap(map[string]string{"LEGACY_URL": value}), slog.New(slog.DiscardHandler), nil); err == nil {
			t.Errorf("LEGACY_URL=%q 應拒絕啟動", value)
		}
	}
}

// 收到停止訊號時，進行中的請求要做完，之後不再接受新連線。
func TestShutdownFinishesActiveRequest(t *testing.T) {
	arrived, release := make(chan struct{}), make(chan struct{})
	legacy := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		close(arrived)
		<-release
		_, _ = io.WriteString(w, "done")
	}))
	defer legacy.Close()
	ctx, stop := context.WithCancel(t.Context())
	defer stop()
	ready, stopped := make(chan net.Addr, 1), make(chan error, 1)
	env := config.FromMap(settings(t, legacy.URL))
	go func() { stopped <- run(ctx, env, slog.New(slog.DiscardHandler), ready) }()
	base := "http://" + (<-ready).String()

	body := make(chan string, 1)
	go func() {
		res, err := http.Get(base + "/slow")
		if err != nil {
			body <- err.Error()
			return
		}
		defer func() { _ = res.Body.Close() }()
		b, _ := io.ReadAll(res.Body)
		body <- string(b)
	}()
	<-arrived
	stop()
	close(release)
	if got := <-body; got != "done" {
		t.Errorf("進行中的請求被中斷：%s", got)
	}
	if err := <-stopped; err != nil {
		t.Errorf("正常停止不應回報錯誤：%v", err)
	}
	if res, err := http.Get(base + "/new"); err == nil {
		_ = res.Body.Close()
		t.Error("停止後仍接受新連線")
	}
}

// 有人停在上傳途中時，期限到了就取消它，不能卡到被強制終止。
func TestShutdownCancelsStalledRequest(t *testing.T) {
	limit, abort := shutdownTimeout, abortTimeout
	shutdownTimeout, abortTimeout = 300*time.Millisecond, time.Second
	defer func() { shutdownTimeout, abortTimeout = limit, abort }()
	ctx, stop := context.WithCancel(t.Context())
	defer stop()
	ready, stopped := make(chan net.Addr, 1), make(chan error, 1)
	env := config.FromMap(settings(t, "http://127.0.0.1:1"))
	go func() { stopped <- run(ctx, env, slog.New(slog.DiscardHandler), ready) }()
	conn, err := net.Dial("tcp", (<-ready).String())
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = conn.Close() }()
	_, _ = io.WriteString(conn, "POST /api/accounts HTTP/1.1\r\nHost: a\r\nContent-Length: 100\r\n\r\n")
	time.Sleep(200 * time.Millisecond) // 等伺服器開始讀取內容
	stop()
	select {
	case err := <-stopped:
		if err == nil {
			t.Error("沒有等到所有請求做完，應回報錯誤")
		}
	case <-time.After(5 * time.Second):
		t.Error("期限過了仍沒有停止")
	}
}

// 金鑰解不開時要停止，不能帶著錯誤的金鑰繼續服務。
func TestRunStopsWhenKeyringIsUnusable(t *testing.T) {
	env := settings(t, "http://127.0.0.1:1")
	env["KEYRING_ENABLE"] = "true"
	err := run(t.Context(), config.FromMap(env), slog.New(slog.DiscardHandler), nil)
	if err == nil || !strings.Contains(err.Error(), "啟動檢查沒有通過") {
		t.Errorf("得到 %v", err)
	}
}

func TestClientTrustsExtraCertificates(t *testing.T) {
	server := httptest.NewTLSServer(http.NotFoundHandler())
	defer server.Close()
	file := filepath.Join(t.TempDir(), "ca.pem")
	if err := os.WriteFile(file, pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: server.Certificate().Raw}), 0o600); err != nil {
		t.Fatal(err)
	}
	for value, trusted := range map[string]bool{"": false, file + ".missing": false, file: true} {
		client := newClient(config.FromMap(map[string]string{"NODE_EXTRA_CA_CERTS": value}), slog.New(slog.DiscardHandler))
		res, err := client.Get(server.URL)
		if err == nil {
			_ = res.Body.Close()
		}
		if (err == nil) != trusted {
			t.Errorf("NODE_EXTRA_CA_CERTS=%q 得到 %v", value, err)
		}
	}
}

// 沒有 Node 的全新安裝：建立資料表，全部的 API 都由 Go 回應，不必設定 GO_ROUTES。
func TestStandaloneFreshInstall(t *testing.T) {
	values := settings(t, "")
	values["GO_ROUTES"], values["SETUP_BOOTSTRAP_TOKEN"] = "public", strings.Repeat("s", 40)
	values["WEB_DIR"] = t.TempDir()
	for name, body := range map[string]string{"index.html": "首頁", "login.html": "登入頁", "404.html": "找不到", "shell.html": "<!--content-->"} {
		if err := os.WriteFile(filepath.Join(values["WEB_DIR"], name), []byte(body), 0o600); err != nil {
			t.Fatal(err)
		}
	}
	s, err := store.Open(t.Context(), values["DATABASE_URL"], 1)
	if err != nil {
		t.Fatal(err)
	}
	defer s.Pool.Close()
	testdb.Exec(t, s, "DROP SCHEMA public CASCADE")
	testdb.Exec(t, s, "CREATE SCHEMA public")
	ctx, stop := context.WithCancel(t.Context())
	defer stop()
	ready, stopped := make(chan net.Addr, 1), make(chan error, 1)
	go func() { stopped <- run(ctx, config.FromMap(values), slog.New(slog.DiscardHandler), ready) }()
	var base string
	select {
	case addr := <-ready:
		base = "http://" + addr.String()
	case err := <-stopped:
		t.Fatal(err)
	}
	get := func(path string) (int, string) {
		res, err := http.Get(base + path)
		if err != nil {
			t.Fatal(err)
		}
		defer func() { _ = res.Body.Close() }()
		body, _ := io.ReadAll(res.Body)
		return res.StatusCode, string(body)
	}
	for range 500 { // 等啟動檢查通過
		if n := testdb.One[int](t, s, "SELECT count(*) FROM information_schema.tables WHERE table_name = 'system_bootstrap'"); n == 1 &&
			testdb.One[int](t, s, "SELECT count(*) FROM system_bootstrap WHERE token_hash <> ''") == 1 {
			break
		}
		time.Sleep(20 * time.Millisecond)
	}
	if n := testdb.One[int](t, s, "SELECT count(*) FROM system_bootstrap WHERE token_hash <> ''"); n != 1 {
		t.Error("沒有建立首次設定憑證")
	}
	for path, want := range map[string]int{"/api/health": 200, "/api/accounts": 401, "/api/not-a-route": 401, "/": 200, "/not-a-page": 404} {
		if code, body := get(path); code != want {
			t.Errorf("%s 得到 %d %s，應為 %d", path, code, body, want)
		}
	}
	stop()
	if err := <-stopped; err != nil {
		t.Error(err)
	}
}

// 自動工作在啟動檢查通過後才開始，停止訊號一到就結束，不會拖到期限。
func TestJobsRunUntilStopped(t *testing.T) {
	ctx, stop := context.WithCancel(t.Context())
	defer stop()
	values := settings(t, "http://127.0.0.1:1")
	s, err := store.Open(t.Context(), values["DATABASE_URL"], 1)
	if err != nil {
		t.Fatal(err)
	}
	defer s.Pool.Close()
	ready, stopped := make(chan net.Addr, 1), make(chan error, 1)
	go func() { stopped <- run(ctx, config.FromMap(values), slog.New(slog.DiscardHandler), ready) }()
	<-ready
	beats := 0
	for range 500 {
		if beats = testdb.One[int](t, s, "SELECT count(*) FROM keyring_rotation_instances"); beats > 0 {
			break
		}
		time.Sleep(20 * time.Millisecond)
	}
	if beats != 1 {
		t.Fatalf("心跳有 %d 筆", beats)
	}
	stop()
	select {
	case err := <-stopped:
		if err != nil {
			t.Errorf("正常停止不應回報錯誤：%v", err)
		}
	case <-time.After(shutdownTimeout / 2):
		t.Error("停止訊號沒有取消自動工作")
	}
}

// 沒有 Node 時網頁由 Go 送出，找不到網頁資料夾就不能啟動。
func TestStandaloneNeedsWebFolder(t *testing.T) {
	missing := filepath.Join(t.TempDir(), "none")
	err := run(t.Context(), config.FromMap(map[string]string{"WEB_DIR": missing}), slog.New(slog.DiscardHandler), nil)
	if err == nil || !strings.Contains(err.Error(), missing) {
		t.Errorf("得到 %v", err)
	}
}
