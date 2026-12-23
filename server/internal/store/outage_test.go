package store_test

import (
	"context"
	"io"
	"log/slog"
	"net"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// gate 是放在測試資料庫前面的 TCP 轉接，可以隨時中斷再恢復，不必動到資料庫本身。
type gate struct {
	target, addr string
	mu           sync.Mutex
	listener     net.Listener
	conns        []net.Conn
}

// newGate 回傳轉接後的連線字串，一開始是中斷的。
func newGate(t *testing.T, s *store.Store) (*gate, string) {
	t.Helper()
	u, err := url.Parse(s.Pool.Config().ConnString())
	if err != nil {
		t.Fatal(err)
	}
	l, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	g := &gate{target: u.Host, addr: l.Addr().String()}
	_ = l.Close()
	t.Cleanup(g.down)
	u.Host = g.addr
	u.RawQuery = ""
	return g, u.String()
}

func (g *gate) up(t *testing.T) {
	t.Helper()
	l, err := net.Listen("tcp", g.addr)
	if err != nil {
		t.Fatal(err)
	}
	g.mu.Lock()
	g.listener = l
	g.mu.Unlock()
	go func() {
		for {
			client, err := l.Accept()
			if err != nil {
				return
			}
			server, err := net.Dial("tcp", g.target)
			if err != nil {
				_ = client.Close()
				continue
			}
			g.mu.Lock()
			g.conns = append(g.conns, client, server)
			g.mu.Unlock()
			go func() { _, _ = io.Copy(server, client); _ = server.Close() }()
			go func() { _, _ = io.Copy(client, server); _ = client.Close() }()
		}
	}()
}

func (g *gate) down() {
	g.mu.Lock()
	defer g.mu.Unlock()
	if g.listener != nil {
		_ = g.listener.Close()
		g.listener = nil
	}
	for _, c := range g.conns {
		_ = c.Close()
	}
	g.conns = nil
}

func connectVia(t *testing.T, dsn string, more map[string]string) *store.Store {
	t.Helper()
	env := map[string]string{"DATABASE_URL": dsn}
	for k, v := range more {
		env[k] = v
	}
	s, err := store.Connect(t.Context(), config.FromMap(env), slog.New(slog.DiscardHandler))
	if err != nil {
		t.Fatal("資料庫連不上時不應中止啟動：", err)
	}
	t.Cleanup(s.Pool.Close)
	return s
}

// queries 是程式存取資料庫的所有方式。
var queries = map[string]func(context.Context, *store.Store) error{
	"QueryRow": func(ctx context.Context, s *store.Store) error {
		var n int
		return s.Pool.QueryRow(ctx, "SELECT 1").Scan(&n)
	},
	"Query": func(ctx context.Context, s *store.Store) error {
		rows, err := s.Pool.Query(ctx, "SELECT 1")
		if err != nil {
			return err
		}
		_, err = pgx.CollectRows(rows, pgx.RowTo[int])
		return err
	},
	"Exec":         func(ctx context.Context, s *store.Store) error { _, err := s.Pool.Exec(ctx, "SELECT 1"); return err },
	"InTx":         func(ctx context.Context, s *store.Store) error { return s.InTx(ctx, selectOne(ctx)) },
	"ReadSnapshot": func(ctx context.Context, s *store.Store) error { return s.ReadSnapshot(ctx, selectOne(ctx)) },
	"VerifySchema": func(ctx context.Context, s *store.Store) error { _, err := s.VerifySchema(ctx); return err },
}

func selectOne(ctx context.Context) func(pgx.Tx) error {
	return func(tx pgx.Tx) error { _, err := tx.Exec(ctx, "SELECT 1"); return err }
}

// settle 回傳 HTTP 層最後送出的狀態碼。
func settle(r *http.Request, err error) int {
	return httpapi.Settle(slog.New(slog.DiscardHandler), r, httpapi.Empty(200), err).Status
}

func wantUnavailable(t *testing.T, s *store.Store) {
	t.Helper()
	for name, query := range queries {
		if err := query(t.Context(), s); settle(httptest.NewRequest("GET", "/", nil), err) != 503 {
			t.Errorf("%s 離線時應回 503，得到 %v", name, err)
		}
	}
}

func waitUntilUp(t *testing.T, s *store.Store) {
	t.Helper()
	deadline := time.Now().Add(10 * time.Second)
	for queries["QueryRow"](t.Context(), s) != nil {
		if time.Now().After(deadline) {
			t.Fatal("資料庫恢復後仍無法查詢")
		}
		time.Sleep(20 * time.Millisecond)
	}
	for name, query := range queries {
		if err := query(t.Context(), s); err != nil {
			t.Errorf("恢復後 %s 失敗：%v", name, err)
		}
	}
}

func TestConnectBeforeDatabaseIsUp(t *testing.T) {
	t.Parallel()
	g, dsn := newGate(t, testdb.New(t))
	s := connectVia(t, dsn, nil)
	wantUnavailable(t, s)
	g.up(t)
	waitUntilUp(t, s)
}

// FAIL-01：中途斷線期間回 503，恢復後不必重啟。
func TestOutageAndRecovery(t *testing.T) {
	t.Parallel()
	g, dsn := newGate(t, testdb.New(t))
	g.up(t)
	s := connectVia(t, dsn, nil)
	waitUntilUp(t, s)

	// 每種查詢方式回報斷線的錯誤都不同，要逐一確認。
	sleep := map[string]func(pgx.Tx) error{
		"Exec": func(tx pgx.Tx) error { _, err := tx.Exec(t.Context(), "SELECT pg_sleep(30)"); return err },
		"帶參數":  func(tx pgx.Tx) error { _, err := tx.Exec(t.Context(), "SELECT pg_sleep($1)", 30); return err },
		"讀單列": func(tx pgx.Tx) error {
			var n int
			return tx.QueryRow(t.Context(), "SELECT 1 FROM pg_sleep(30)").Scan(&n)
		},
		"讀多列": func(tx pgx.Tx) error {
			rows, err := tx.Query(t.Context(), "SELECT 1 FROM pg_sleep(30)")
			if err != nil {
				return err
			}
			_, err = pgx.CollectRows(rows, pgx.RowTo[int])
			return err
		},
	}
	var running sync.WaitGroup
	for name, query := range sleep {
		running.Go(func() {
			if err := s.InTx(t.Context(), query); settle(httptest.NewRequest("GET", "/", nil), err) != 503 {
				t.Errorf("%s進行中斷線應回 503，得到 %v", name, err)
			}
		})
	}
	time.Sleep(200 * time.Millisecond)
	g.down()
	running.Wait()
	wantUnavailable(t, s)
	g.up(t)
	waitUntilUp(t, s)
}

// 剛歸還的連線不會先檢查就直接使用，這時才發現斷線也要回 503，下一次就正常。
func TestConnectionLostWhileIdle(t *testing.T) {
	t.Parallel()
	g, dsn := newGate(t, testdb.New(t))
	g.up(t)
	s := connectVia(t, dsn, map[string]string{"DATABASE_POOL_MAX": "1"})
	waitUntilUp(t, s)
	g.down()
	g.up(t)
	if err := queries["QueryRow"](t.Context(), s); settle(httptest.NewRequest("GET", "/", nil), err) != 503 {
		t.Errorf("得到 %v", err)
	}
	if err := queries["QueryRow"](t.Context(), s); err != nil {
		t.Errorf("應換一條新連線：%v", err)
	}
}

// 管理員重啟資料庫時，伺服器會主動中止連線。
func TestTerminatedByServer(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	err := s.InTx(t.Context(), func(tx pgx.Tx) error {
		pid := tx.Conn().PgConn().PID()
		testdb.Exec(t, s, "SELECT pg_terminate_backend($1)", pid)
		_, err := tx.Exec(t.Context(), "SELECT 1")
		return err
	})
	if !store.IsUnavailable(err) {
		t.Errorf("連線被伺服器中止應視為離線，得到 %v", err)
	}
	if err := queries["InTx"](t.Context(), s); err != nil {
		t.Error("之後應自動換一條連線：", err)
	}
}

// 對方收下連線卻不回應時，要在期限內放棄。
func TestUnresponsiveDatabase(t *testing.T) {
	t.Parallel()
	l, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = l.Close() }()
	started := time.Now()
	s := connectVia(t, "postgres://u:p@"+l.Addr().String()+"/a", map[string]string{"POSTGRES_CONNECTION_TIMEOUT_MS": "200"})
	if err := queries["QueryRow"](t.Context(), s); !store.IsUnavailable(err) {
		t.Errorf("得到 %v", err)
	}
	if took := time.Since(started); took > 3*time.Second {
		t.Errorf("花了 %v 才放棄", took)
	}
}

func TestOrdinaryErrorsAreNotOutages(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	testdb.User(t, s, "u1")
	for name, sql := range map[string]string{
		"唯一限制": "INSERT INTO users SELECT * FROM users",
		"檢查限制": "INSERT INTO recurring (id, user_id, type, amount, frequency, start_date) VALUES ('r', 'u1', '不存在', 1, 'monthly', '2026-01-01')",
		"語法錯誤": "SELEC 1",
		"除以零":  "SELECT 1/0",
	} {
		_, err := s.Pool.Exec(t.Context(), sql)
		if status := settle(httptest.NewRequest("GET", "/", nil), err); err == nil || status != 500 {
			t.Errorf("%s 應為 500，得到 %d %v", name, status, err)
		}
	}
	var id string
	if err := s.Pool.QueryRow(t.Context(), "SELECT id FROM users WHERE id = 'none'").Scan(&id); store.IsUnavailable(err) {
		t.Errorf("查無資料不是離線：%v", err)
	}

	ctx, cancel := context.WithCancel(t.Context())
	time.AfterFunc(100*time.Millisecond, cancel)
	_, err := s.Pool.Exec(ctx, "SELECT pg_sleep(30)")
	if status := settle(httptest.NewRequest("GET", "/", nil).WithContext(ctx), err); store.IsUnavailable(err) || status == 503 {
		t.Errorf("使用者取消不是離線：%d %v", status, err)
	}
	if err := queries["QueryRow"](ctx, s); store.IsUnavailable(err) {
		t.Errorf("取消後才要連線也不是離線：%v", err)
	}
	short, stop := context.WithTimeout(t.Context(), 100*time.Millisecond)
	defer stop()
	if _, err := s.Pool.Exec(short, "SELECT pg_sleep(30)"); store.IsUnavailable(err) {
		t.Errorf("查詢太久不是離線：%v", err)
	}
}

func TestInvalidSettings(t *testing.T) {
	log := slog.New(slog.DiscardHandler)
	for _, raw := range []string{"", "  ", "not a url at all", "mysql://user:hunter2@h/a", "postgres://user:hunter2@h:port/a",
		"postgres://user:hunter2@h/a?sslmode=require&sslrootcert=/missing-hunter2.pem"} {
		for name, open := range map[string]func(config.Env) error{
			"DATABASE_URL": func(env config.Env) error { _, err := store.Connect(t.Context(), env, log); return err },
			"DIRECT_URL":   func(env config.Env) error { _, err := store.OpenDirect(t.Context(), env); return err },
		} {
			err := open(config.FromMap(map[string]string{name: raw}))
			if err == nil || store.IsUnavailable(err) || strings.Contains(err.Error(), "hunter2") || !strings.Contains(err.Error(), "_URL") {
				t.Errorf("%s=%q 得到 %v", name, raw, err)
			}
		}
	}
}

func TestOpenDirect(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	dsn := s.Pool.Config().ConnString()
	for _, env := range []map[string]string{
		{"DIRECT_URL": dsn, "DATABASE_URL": "postgres://127.0.0.1:1/wrong"},
		{"DATABASE_URL": dsn, "DIRECT_URL": " "},
	} {
		conn, err := store.OpenDirect(t.Context(), config.FromMap(env))
		if err != nil {
			t.Fatal(err)
		}
		// 工作階段鎖在專用連線上，不會隨著交易結束而放開。
		if _, err := conn.Exec(t.Context(), "SELECT pg_advisory_lock(1)"); err != nil {
			t.Fatal(err)
		}
		if testdb.One[bool](t, s, "SELECT pg_try_advisory_lock(1)") {
			t.Error("專用連線沒有持有鎖")
		}
		if err := conn.Close(t.Context()); err != nil {
			t.Fatal(err)
		}
	}
	_, err := store.OpenDirect(t.Context(), config.FromMap(map[string]string{"DIRECT_URL": "postgres://127.0.0.1:1/a"}))
	if !store.IsUnavailable(err) {
		t.Errorf("連不上應視為離線：%v", err)
	}
}
