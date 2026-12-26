// Package testdb 給測試使用，每個測試複製一個獨立的資料庫。
//
// 只接受 TEST_DATABASE_URL 指定、名稱以 _test 或 _e2e 結尾的拋棄式測試庫，
// 不讀 .env，也不讀 DATABASE_URL。正式程式不可匯入這個套件。
package testdb

import (
	"context"
	"crypto/sha256"
	_ "embed"
	"fmt"
	// nosemgrep: go.lang.security.audit.crypto.math_random.math-random-used -- 只用來打散測試的重試時間
	"math/rand/v2"
	"net/url"
	"os"
	"regexp"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/es94111/AssetPilot/server/db"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/store"
)

// Workers 是併發測試同時送出的請求數。
const Workers = 20

// legacy 是從 SQLite 時代一路升級上來的資料庫結構，欄位的型別、預設值、限制都和全新安裝不同，
// 還少了幾個沒有用到的欄位。v6 不會補齊，正式站就是這一種，所以兩種結構都要能用。
//
//go:embed legacy.sql
var legacy string

//go:embed legacy_defaults.sql
var legacyDefaults string

var upgrades = strings.Join(db.Upgrades, "\n")

// Legacy 表示這次測試使用舊結構：TEST_SCHEMA=legacy go test ./...
func Legacy() bool { return os.Getenv("TEST_SCHEMA") == "legacy" }

// relaxed 是 legacy_defaults.sql 放寬以後的定義。正式站的資料庫不是這樣，所以只在測試時接受，
// 不寫進 db/schema.legacy。其他放寬的欄位和全新的結構相同，不必列出。
const relaxed = `
column	accounts.exclude_from_total	double precision DEFAULT 0
column	accounts.updated_at	double precision DEFAULT 0
column	budgets.created_at	double precision
column	budgets.updated_at	double precision
column	monthly_report_send_log.schedule_id	text DEFAULT ''::text
column	recurring.is_active	double precision DEFAULT 1
column	recurring.needs_attention	double precision DEFAULT 0
column	recurring.updated_at	double precision DEFAULT 0
column	stock_settings.updated_at	double precision DEFAULT 0
column	transactions.exclude_from_stats	double precision DEFAULT 0
column	transactions.updated_at	double precision
column	user_settings.updated_at	double precision
`

func init() {
	if Legacy() {
		db.Legacy += relaxed
	}
}

func schema() string {
	if Legacy() {
		return legacy + legacyDefaults + upgrades
	}
	return db.Schema
}

var allowed = regexp.MustCompile(`^/[a-zA-Z0-9_]+_(test|e2e)$`)

// New 複製一個只給這個測試用的資料庫，結構和預設資料與 Node 的 initDB() 相同。
// 測試結束時自動刪除。
func New(t testing.TB) *store.Store {
	t.Helper()
	return NewSize(t, 5)
}

// NewSize 可以指定連線池大小。併發測試用 Workers，並先呼叫 Warm。
func NewSize(t testing.TB, conns int32) *store.Store {
	t.Helper()
	return open(t, conns, schema())
}

// NewFresh 和 New 相同，但一律使用全新安裝的結構。只給檢查 db/schema.sql 本身，或需要兩種結構互相比較的測試使用。
func NewFresh(t testing.TB) *store.Store {
	t.Helper()
	return open(t, 5, db.Schema)
}

// NewLegacy 和 NewSize 相同，但一律使用舊結構，見 legacy。
func NewLegacy(t testing.TB, conns int32) *store.Store {
	t.Helper()
	return open(t, conns, legacy+upgrades)
}

func open(t testing.TB, conns int32, structure string) *store.Store {
	t.Helper()
	base := baseURL(t)
	source := template(t, base, structure)
	name := "ap_" + ids.New() + "_test"
	admin(t, base, "CREATE DATABASE "+quote(name)+" TEMPLATE "+quote(source))
	t.Cleanup(func() { admin(t, base, "DROP DATABASE IF EXISTS "+quote(name)+" WITH (FORCE)") })
	s, err := store.OpenTimeout(t.Context(), named(base, name), conns, 30*time.Second)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(s.Pool.Close)
	return s
}

func quote(name string) string { return pgx.Identifier{name}.Sanitize() }

func named(base *url.URL, database string) string {
	u := *base
	u.Path = "/" + database
	return u.String()
}

func baseURL(t testing.TB) *url.URL {
	t.Helper()
	u, err := url.Parse(os.Getenv("TEST_DATABASE_URL"))
	if err != nil || (u.Scheme != "postgres" && u.Scheme != "postgresql") || u.Hostname() == "" || !allowed.MatchString(u.Path) || u.RawQuery != "" {
		t.Fatal("請提供 TEST_DATABASE_URL，僅限無查詢參數且名稱以 _test 或 _e2e 結尾的隔離測試庫")
	}
	return u
}

func connect(ctx context.Context, t testing.TB, dsn string) *pgx.Conn {
	t.Helper()
	c, err := pgx.Connect(ctx, dsn)
	if err != nil {
		t.Fatal("無法連線到測試資料庫：", err)
	}
	return c
}

// admin 用自己的期限，測試結束後的清理才不會因為 t.Context 已取消而失敗。
func admin(t testing.TB, base *url.URL, sql string) {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	c := connect(ctx, t, base.String())
	defer func() { _ = c.Close(ctx) }()
	if _, err := c.Exec(ctx, sql); err != nil {
		t.Fatal(err)
	}
}

var (
	templateMu sync.Mutex
	templates  = map[string]string{} // 結構 → 已經建好的範本名稱
)

// template 準備範本資料庫。名稱含結構檔的雜湊，結構改變時會自動建立新的。
func template(t testing.TB, base *url.URL, structure string) string {
	t.Helper()
	templateMu.Lock()
	defer templateMu.Unlock()
	if name := templates[structure]; name != "" {
		return name
	}
	sum := sha256.Sum256([]byte(structure + "\x00" + db.Seed))
	name := fmt.Sprintf("ap_template_%x_test", sum[:8])
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
	defer cancel()
	c := connect(ctx, t, base.String())
	defer func() { _ = c.Close(ctx) }() // 同時放開下面的鎖
	// 多個套件的測試會同時執行，只讓第一個建立範本。
	script(ctx, t, c, "SELECT pg_advisory_lock(hashtextextended('assetpilot:test-template', 0))")
	var ready bool
	// 建好才會關閉連線權限，中途失敗的範本不會被誤用。
	if err := c.QueryRow(ctx, "SELECT EXISTS (SELECT FROM pg_database WHERE datname = $1 AND NOT datallowconn)", name).Scan(&ready); err != nil {
		t.Fatal(err)
	}
	if !ready {
		script(ctx, t, c, "DROP DATABASE IF EXISTS "+quote(name)+" WITH (FORCE)")
		script(ctx, t, c, "CREATE DATABASE "+quote(name))
		fill := connect(ctx, t, named(base, name))
		script(ctx, t, fill, structure)
		script(ctx, t, fill, db.Seed)
		if err := fill.Close(ctx); err != nil {
			t.Fatal(err)
		}
		script(ctx, t, c, "ALTER DATABASE "+quote(name)+" WITH ALLOW_CONNECTIONS false")
	}
	templates[structure] = name
	return name
}

// script 用簡單查詢協定執行，結構檔有很多句才能一次送出。
func script(ctx context.Context, t testing.TB, c *pgx.Conn, sql string) {
	t.Helper()
	if _, err := c.PgConn().Exec(ctx, sql).ReadAll(); err != nil {
		t.Fatal(err)
	}
}

// Exec 執行一句 SQL，失敗就中止測試。
func Exec(t testing.TB, s *store.Store, sql string, args ...any) {
	t.Helper()
	if _, err := s.Pool.Exec(t.Context(), sql, args...); err != nil {
		t.Fatal(err)
	}
}

// One 讀取一個值，例如 testdb.One[int](t, s, "SELECT count(*) FROM transactions")。
func One[T any](t testing.TB, s *store.Store, sql string, args ...any) T {
	t.Helper()
	var v T
	if err := s.Pool.QueryRow(t.Context(), sql, args...).Scan(&v); err != nil {
		t.Fatal(err)
	}
	return v
}

// StringRules 回報資料庫能不能關閉 standard_conforming_strings。PostgreSQL 19 起不能，只能略過這一項設定。
func StringRules(t testing.TB, s *store.Store) bool {
	t.Helper()
	return One[int](t, s, "SELECT current_setting('server_version_num')::int") < 190000
}

// User 新增一個可登入的一般使用者，其他欄位用資料表的預設值。
func User(t testing.TB, s *store.Store, id string) {
	t.Helper()
	Exec(t, s, `INSERT INTO users (id, email, password_hash, display_name, is_admin, admin_role, created_at)
		VALUES ($1, $1 || '@example.test', 'disabled', $1, 0, '', '2026-01-01T00:00:00.000Z')`, id)
}

// Together 讓 n 個工作在同一瞬間起跑，全部做完才回傳。
func Together(n int, fn func(i int)) {
	var ready, done sync.WaitGroup
	start := make(chan struct{})
	for i := range n {
		ready.Add(1)
		done.Go(func() { ready.Done(); <-start; fn(i) })
	}
	ready.Wait()
	close(start)
	done.Wait()
}

// Warm 先借滿 n 條連線再歸還，確認有 n 個不同的 PostgreSQL 後端可用。
//
// 不先開滿連線，請求會因為逐一建立連線而排隊，併發測試就測不出問題。
// 一個測試只能呼叫一次。有對照組時，每個案例各自放進 t.Run。
func Warm(t testing.TB, s *store.Store, n int) {
	t.Helper()
	takeTurn(t)
	ctx, cancel := context.WithTimeout(t.Context(), 30*time.Second)
	defer cancel()
	held := make(chan *pgxpool.Conn, n)
	Together(n, func(int) {
		conn, err := s.Pool.Acquire(ctx)
		if err != nil {
			t.Error(err)
			return
		}
		held <- conn
	})
	close(held)
	backends := map[uint32]bool{}
	for conn := range held {
		backends[conn.Conn().PgConn().PID()] = true
		conn.Release()
	}
	if len(backends) != n {
		t.Fatalf("只準備好 %d 條連線，需要 %d 條", len(backends), n)
	}
}

var turns sync.Map // 正在進行的併發測試名稱

// takeTurn 限制同時進行的併發測試，避免多個套件一起執行時用光資料庫連線。
// CI 的 PostgreSQL 上限是 300 條，每個併發測試用 22 條，其他套件同時也要連線，所以最多三個同時跑。
func takeTurn(t testing.TB) {
	t.Helper()
	// 輪到之後要等測試結束才放開。同一個測試再排一次，抽到同一把鎖就會永遠等自己。
	for name := t.Name(); name != ""; name = name[:max(0, strings.LastIndexByte(name, '/'))] {
		if _, held := turns.Load(name); held {
			t.Fatal("一個測試只能呼叫一次 testdb.Warm，多個案例請各自放進 t.Run")
		}
	}
	turns.Store(t.Name(), true)
	t.Cleanup(func() { turns.Delete(t.Name()) })
	c := connect(t.Context(), t, baseURL(t).String())
	t.Cleanup(func() {
		ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
		defer cancel()
		_ = c.Close(ctx) // 結束連線就會放開鎖
	})
	if _, err := c.Exec(t.Context(), "SELECT pg_advisory_lock(hashtextextended('assetpilot:test-concurrency', $1))", rand.IntN(3)); err != nil {
		t.Fatal(err)
	}
}
