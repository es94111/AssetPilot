package backup

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const (
	nodeBigint = "9007199254740991"    // JavaScript 能精確表示的最大整數
	goBigint   = "9223372036854775807" // Node 匯出時會變成 9223372036854776000
)

// writeArchive 用 Go 匯出一份加密備份。
func writeArchive(t testing.TB, s *Service) string {
	t.Helper()
	f, size, err := s.encryptedFile(t.Context(), testPhrase)
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = f.Close() }()
	if _, err := os.Stat(f.Name()); !errors.Is(err, os.ErrNotExist) {
		t.Error("暫存檔要立刻移除名稱：", err)
	}
	name := filepath.Join(t.TempDir(), "backup.apb")
	b, err := io.ReadAll(f)
	if err != nil || int64(len(b)) != size {
		t.Fatal(len(b), size, err)
	}
	if err := os.WriteFile(name, b, 0o600); err != nil {
		t.Fatal(err)
	}
	return name
}

func openFile(t testing.TB, name string) SQLSource {
	t.Helper()
	f, err := os.Open(name)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = f.Close() })
	info, err := f.Stat()
	if err != nil {
		t.Fatal(err)
	}
	source, err := OpenArchive(f, info.Size(), testPhrase)
	if err != nil {
		t.Fatal(err)
	}
	return source
}

func dumpText(t testing.TB, s *Service, o SQLOptions) string {
	t.Helper()
	var b strings.Builder
	if _, err := s.CreateSQL(t.Context(), &b, o); err != nil {
		t.Fatal(err)
	}
	return b.String()
}

// 每種組合都要還原出每張表相同的內容，結構、觸發器與函式也要相同。
func TestRoundTripWithNode(t *testing.T) {
	t.Parallel()
	for _, c := range []struct {
		name, from, to, bigint string
		aged                   bool // 從舊版升級上來的資料庫
	}{
		{"Go 匯出、Go 還原", "go", "go", goBigint, false},
		{"Node 匯出、Go 還原", "node", "go", nodeBigint, false},
		{"Go 匯出、Node 還原", "go", "node", nodeBigint, false},
		{"Node 匯出、Node 還原", "node", "node", nodeBigint, false},
		{"舊資料庫，Node 匯出、Go 還原", "node", "go", nodeBigint, true},
		{"舊資料庫，Go 匯出、Node 還原", "go", "node", nodeBigint, true},
	} {
		t.Run(c.name, func(t *testing.T) {
			t.Parallel()
			source, target := testdb.New(t), testdb.New(t)
			fill(t, source, c.bigint)
			if c.aged {
				ageSchema(t, source)
			}
			file := filepath.Join(t.TempDir(), "node.apb")
			if c.from == "node" {
				node(t, source, "export", file)
			} else {
				file = writeArchive(t, newService(t, source, nil))
			}
			want := contents(t, source) // Node 啟動時會補預設資料，所以匯出後才讀
			if len(want) != tableCount() {
				t.Fatalf("有 %d 張表，應為 %d 張", len(want), tableCount())
			}
			for table, summary := range want {
				if strings.HasPrefix(summary, "0 ") {
					t.Errorf("%s 沒有測試資料", table)
				}
			}
			testdb.User(t, target, "只在目標庫，還原後要消失")
			if c.to == "node" {
				node(t, target, "import", file)
			} else if err := newService(t, target, nil).RestoreSQL(t.Context(), openFile(t, file), RestoreOptions{}); err != nil {
				t.Fatal(err)
			} else {
				want = forgotten(want)
			}
			diff(t, c.name, contents(t, target), want)
			if structure(t, target) != structure(t, source) {
				t.Error("還原後的資料表、索引、限制、觸發器或函式和原本不同")
			}
			if extra, err := target.VerifySchema(t.Context()); err != nil || len(extra) > 0 {
				t.Error("還原後過不了啟動檢查：", extra, err)
			}
		})
	}
}

// Node 和 Go 對同一個資料庫匯出的 SQL，每一行都要相同。
func TestSameSQLAsNode(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	fill(t, s, nodeBigint)
	testdb.Exec(t, s, `CREATE TABLE extra_types (id varchar(12) PRIMARY KEY, c char(3), n numeric(12,4), i integer, tags text[], "Odd ""name" boolean)`)
	testdb.Exec(t, s, `INSERT INTO extra_types VALUES ('a', 'b', -1.5, -7, NULL, false), ('b', NULL, NULL, NULL, NULL, NULL)`)
	file := filepath.Join(t.TempDir(), "node.apb")
	node(t, s, "export", file)
	body := func(sql string) string {
		lines := strings.SplitN(sql, "\n", 3)
		if len(lines) != 3 || lines[0] != backupHeader || !strings.HasPrefix(lines[1], "-- created_at: ") || len(lines[1]) != 39 {
			t.Fatal("備份開頭的格式不符")
		}
		return lines[2]
	}
	// Go 把外部鍵移到最後，所以排序後才比較。
	lines := func(text string) []string {
		list := strings.Split(body(text), "\n")
		slices.Sort(list)
		return list
	}
	// PostgreSQL 18 起把 NOT NULL 也列為限制，Node 會再寫一次。Go 只寫在欄位上，還原後的結構相同。
	notNull := regexp.MustCompile(`^ALTER TABLE "\w+" ADD CONSTRAINT "\w+" NOT NULL "?\w+"?;$`)
	want, got := lines(readAll(t, openFile(t, file))), lines(dumpText(t, newService(t, s, nil), SQLOptions{LimitSize: true}))
	want = slices.DeleteFunc(want, notNull.MatchString)
	for i := range min(len(want), len(got)) {
		if want[i] != got[i] {
			t.Fatalf("Go   %.300s\nNode %.300s", got[i], want[i])
		}
	}
	if len(want) != len(got) {
		t.Fatalf("行數不同：Go %d、Node %d", len(got), len(want))
	}
}

var errDisk = errors.New("磁碟讀取失敗")

// interrupt 是一個空的讀取來源，讀到這裡時執行 fn。
type interrupt func() error

func (f interrupt) Read([]byte) (int, error) {
	if err := f(); err != nil {
		return 0, err
	}
	return 0, io.EOF
}

// halfway 第一次讀取正常通過檢查，第二次（真正執行時）讀到一半執行 fn。
func halfway(sql string, fn func() error) SQLSource {
	opened := 0
	return func() (io.ReadCloser, error) {
		if opened++; opened == 1 {
			return SQLText(sql)()
		}
		return io.NopCloser(io.MultiReader(strings.NewReader(sql[:len(sql)/2]), interrupt(fn), strings.NewReader(sql[len(sql)/2:]))), nil
	}
}

// killRestore 中斷還原使用的連線。還原時只有它持有 users 的獨占鎖。
func killRestore(t testing.TB, s *store.Store) {
	ctx := context.Background()
	conn, err := pgx.Connect(ctx, databaseURL(s))
	if err != nil {
		t.Error(err)
		return
	}
	defer func() { _ = conn.Close(ctx) }()
	var killed int
	if err := conn.QueryRow(ctx, `SELECT count(pg_terminate_backend(pid)) FROM (SELECT DISTINCT pid FROM pg_locks
		WHERE mode = 'AccessExclusiveLock' AND granted AND locktype = 'relation'
		  AND database = (SELECT oid FROM pg_database WHERE datname = current_database())) x`).Scan(&killed); err != nil || killed != 1 {
		t.Errorf("中斷了 %d 條還原中的連線 %v", killed, err)
	}
}

// 還原途中發生任何錯誤，資料庫都要和原本完全相同。
func TestFailedRestoreChangesNothing(t *testing.T) {
	t.Parallel()
	origin := testdb.New(t)
	fill(t, origin, goBigint)
	sql := dumpText(t, newService(t, origin, nil), SQLOptions{})
	const commit = "\nCOMMIT;\n"
	add := func(statement string) SQLSource {
		return SQLText(strings.Replace(sql, commit, "\n"+statement+commit, 1))
	}

	s := testdb.New(t)
	testdb.User(t, s, "原本的使用者")
	testdb.Exec(t, s, "CREATE TABLE local_only (note text)")
	testdb.Exec(t, s, "INSERT INTO local_only VALUES ('還在')")
	service := newService(t, s, nil)
	before, shape := contents(t, s), structure(t, s)
	refuse := RestoreOptions{BeforeApply: func(context.Context, pgx.Tx, []string) error { return os.ErrPermission }}
	for _, c := range []struct {
		name    string
		source  SQLSource
		options RestoreOptions
		applied bool // 已經開始執行才失敗
	}{
		{name: "不是備份", source: SQLText("SELECT 1;")},
		{name: "少了結尾", source: SQLText(strings.TrimSuffix(sql, commit))},
		{name: "截掉一半", source: SQLText(sql[:len(sql)/2])},
		{name: "夾帶其他指令", source: add("DELETE FROM users;")},
		{name: "回復副本寫入失敗", source: SQLText(sql), options: refuse},
		{name: "資料型別錯誤", source: add(`CREATE TABLE "typed" ("n" integer NOT NULL);` + "\n" + `INSERT INTO "typed" ("n") VALUES ('x');`), applied: true},
		{name: "違反必填限制", source: add(`CREATE TABLE "typed" ("n" integer NOT NULL);` + "\n" + `INSERT INTO "typed" ("n") VALUES (NULL);`), applied: true},
		{name: "重複建立資料表", source: add(`CREATE TABLE "users" ("id" text);`), applied: true},
		{name: "讀取檔案失敗", source: halfway(sql, func() error { return errDisk }), applied: true},
		{name: "資料庫連線中斷", source: halfway(sql, func() error { killRestore(t, s); return nil }), applied: true},
	} {
		err := service.RestoreSQL(t.Context(), c.source, c.options)
		var failed *TransactionError
		if err == nil || errors.As(err, &failed) != c.applied || c.applied && !failed.RolledBack {
			t.Errorf("%s：得到 %v", c.name, err)
		}
		diff(t, c.name, contents(t, s), before)
		if structure(t, s) != shape {
			t.Errorf("%s：資料庫結構改變了", c.name)
		}
	}
	ctx, cancel := context.WithCancel(t.Context())
	if err := service.RestoreSQL(ctx, halfway(sql, func() error { cancel(); return nil }), RestoreOptions{}); err == nil {
		t.Error("途中取消應失敗")
	}
	diff(t, "途中取消", contents(t, s), before)
	if err := service.RestoreSQL(t.Context(), SQLText(sql), RestoreOptions{DropIntroducedTables: []string{"local_only"}}); err != nil {
		t.Fatal("同一份備份最後要能還原：", err)
	}
	diff(t, "還原成功", contents(t, s), forgotten(contents(t, origin)))
}

// 備份裡的登入可能之後才登出，手機也可能換了人用。還原後不能照著備份通知，要等 App 重新登記。
func TestRestoreForgetsPhones(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	testdb.User(t, s, "before")
	testdb.User(t, s, "after")
	testdb.Exec(t, s, "INSERT INTO login_sessions (id, user_id, token_hash, device_name, ip_address, login_at) VALUES ('a', 'before', '', '', '', 1), ('b', 'after', '', '', '', 1)")
	testdb.Exec(t, s, "INSERT INTO push_devices (id, user_id, session_id, platform, token, created_at, updated_at) VALUES ('d', 'before', 'a', 'android', 'same-phone', 1, 1)")
	service := newService(t, s, nil)
	sql := dumpText(t, service, SQLOptions{})
	testdb.Exec(t, s, "UPDATE login_sessions SET revoked_at = 5 WHERE id = 'a'")
	testdb.Exec(t, s, "UPDATE push_devices SET user_id = 'after', session_id = 'b'")
	if err := service.RestoreSQL(t.Context(), SQLText(sql), RestoreOptions{}); err != nil {
		t.Fatal(err)
	}
	if n := testdb.One[int](t, s, "SELECT count(*) FROM login_sessions WHERE id = 'a' AND revoked_at = 0"); n != 1 {
		t.Fatal("測試的前提不成立")
	}
	if n := testdb.One[int](t, s, "SELECT count(*) FROM push_devices"); n != 0 {
		t.Errorf("還原後留下 %d 支手機", n)
	}
}

// 舊版備份沒有發票、手機通知和 AI 工具的逐項權限：還原後要補齊結構，也不能留下目前的內容。
func TestRestoreOlderBackup(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	service, shape := newService(t, s, nil), structure(t, s)
	fill(t, s, goBigint)

	old := testdb.New(t)
	testdb.User(t, old, "old")
	testdb.Exec(t, old, `INSERT INTO report_schedules (id, user_id, freq, enabled, notify_email, created_at, updated_at) VALUES ('r', 'old', 'daily', 1, 0, 0, 0)`)
	testdb.Exec(t, old, "DROP TABLE "+strings.Join(store.LaterTables, ", ")+" CASCADE")
	testdb.Exec(t, old, "ALTER TABLE user_settings DROP COLUMN invoice_allocation_method")
	testdb.Exec(t, old, "ALTER TABLE mcp_credentials DROP COLUMN read_tools")
	testdb.Exec(t, old, "ALTER TABLE mcp_oauth_connections DROP COLUMN read_tools, DROP COLUMN expires_at")
	sql := dumpText(t, newService(t, old, nil), SQLOptions{})
	// 經過 Windows 編輯器的檔案會有 BOM 和 CRLF。
	if err := service.RestoreSQL(t.Context(), SQLText("\ufeff\r\n"+strings.ReplaceAll(sql, "\n", "\r\n")), RestoreOptions{}); err != nil {
		t.Fatal(err)
	}
	if structure(t, s) != shape {
		_, err := s.VerifySchema(t.Context())
		t.Error("補齊後的結構和目前版本不同：", err)
	}
	for _, name := range store.LaterTables {
		if n := testdb.One[int](t, s, "SELECT count(*) FROM "+name); n != 0 {
			t.Errorf("%s 留下了 %d 筆還原前的資料", name, n)
		}
	}
	if testdb.One[int64](t, s, "SELECT enabled FROM report_schedules") != 0 {
		t.Error("沒有 Email 的排程應停用")
	}
	testdb.Exec(t, s, `INSERT INTO expense_invoices (id, user_id, invoice_number, issue_date, issued_at, period, seller_name, seller_id, invoice_total, details_discount_total, auto_match_blocked, fully_voucher_covered, allocation_method)
		VALUES ('i', 'old', 'AB12345678', '2026-11-08', '2026-11-08', '11512', 'x', '', 120, '0', false, false, 'proportional')`)
	testdb.Exec(t, s, `INSERT INTO transactions (id, user_id, type, date, currency, amount) VALUES ('t', 'old', 'expense', '2026-11-08', 'TWD', 120)`)
	if got := testdb.One[*string](t, s, "SELECT transaction_id FROM expense_invoices"); got == nil || *got != "t" {
		t.Error("還原後發票沒有自動配對")
	}
}

// 缺少欄位的舊備份：還原後需要登入的功能會全部停用，連再還原一次都做不到，所以要整個取消。
// 後面有沒有 Node 都一樣，Node 要重新啟動才會補齊結構。
func TestRestoreRefusesOlderStructure(t *testing.T) {
	t.Parallel()
	old := testdb.New(t)
	testdb.User(t, old, "old")
	testdb.Exec(t, old, "ALTER TABLE users DROP COLUMN timezone")
	sql := dumpText(t, newService(t, old, nil), SQLOptions{})
	s := testdb.New(t)
	testdb.User(t, s, "new")
	before, shape := contents(t, s), structure(t, s)
	for _, legacy := range []string{"", "http://127.0.0.1:3001"} {
		err := newService(t, s, map[string]string{"LEGACY_URL": legacy}).RestoreSQL(t.Context(), SQLText(sql), RestoreOptions{})
		var failed *TransactionError
		var refused *RefusedError
		if !errors.As(err, &failed) || !failed.RolledBack || !errors.As(err, &refused) || !strings.Contains(refused.Message, "版本較舊") {
			t.Errorf("LEGACY_URL=%q 得到 %v", legacy, err)
		}
		diff(t, "拒絕後", contents(t, s), before)
		if structure(t, s) != shape {
			t.Error("拒絕後結構改變了")
		}
	}
}

func TestTransformRow(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	fill(t, s, goBigint)
	sql := dumpText(t, newService(t, s, nil), SQLOptions{TransformRow: func(r *Row) bool {
		if r.Table == "webhook_subscriptions" {
			r.Set("secret_encrypted", "")
			r.Set("沒有這一欄", "x")
		}
		return r.Table != "users"
	}})
	if strings.Contains(sql, `INSERT INTO "users"`) || !strings.Contains(sql, `CREATE TABLE "users"`) {
		t.Error("應略過 users 的資料列，保留資料表")
	}
	if strings.Contains(sql, "webhook_subscriptions-secret_encrypted") || !strings.Contains(sql, "webhook_subscriptions-url") {
		t.Error("應只清空密鑰")
	}
}

// 還原時別人還在寫入：每一筆存成功的資料，都要在回復副本或還原後的資料庫找得到。
// 對照組照 Node 的順序，先匯出副本再還原。Node 期間整個程式都停住，Go 照做就會遺失中間的資料。
func TestNoWriteIsLostDuringRestore(t *testing.T) {
	t.Parallel()
	for _, locked := range []bool{false, true} {
		t.Run(fmt.Sprintf("先鎖住資料表=%t", locked), func(t *testing.T) {
			t.Parallel()
			s := testdb.New(t)
			service := newService(t, s, nil)
			testdb.Exec(t, s, "CREATE TABLE probe (id text)")
			sql := dumpText(t, service, SQLOptions{}) // 這時是空的，還原會清掉之後寫入的資料
			testdb.Exec(t, s, "INSERT INTO probe VALUES ('early')")
			late := func() {
				if _, err := s.Pool.Exec(t.Context(), "INSERT INTO probe VALUES ('late')"); err != nil {
					t.Error("沒有存成功：", err)
				}
			}
			var copied bytes.Buffer
			var writer sync.WaitGroup
			var options RestoreOptions
			if locked {
				options.BeforeApply = func(ctx context.Context, tx pgx.Tx, _ []string) error {
					_, err := dump(ctx, tx, &copied, fixedNow, SQLOptions{LimitSize: true})
					// 副本完成後才寫入，要卡在資料表鎖上，等還原完才進新的資料表。
					writer.Go(late)
					waitFor(t, "寫入卡在鎖上", func() bool {
						return testdb.One[int](t, s, "SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'") == 1
					})
					return err
				}
			} else {
				if _, err := service.CreateSQL(t.Context(), &copied, SQLOptions{LimitSize: true}); err != nil {
					t.Fatal(err)
				}
				late()
			}
			err := service.RestoreSQL(t.Context(), SQLText(sql), options)
			writer.Wait()
			if err != nil {
				t.Fatal(err)
			}
			if !strings.Contains(copied.String(), "'early'") {
				t.Error("回復副本少了還原前的資料")
			}
			kept := strings.Contains(copied.String(), "'late'") || testdb.One[int](t, s, "SELECT count(*) FROM probe WHERE id = 'late'") == 1
			if kept != locked {
				t.Errorf("副本完成後存成功的資料還在=%t，應為 %t", kept, locked)
			}
		})
	}
}

// waitFor 等到條件成立，最多 2 分鐘，電腦忙的時候 20 個還原要花很久。
func waitFor(t testing.TB, what string, ready func() bool) {
	t.Helper()
	for deadline := time.Now().Add(2 * time.Minute); !ready(); time.Sleep(10 * time.Millisecond) {
		if time.Now().After(deadline) {
			t.Error("等不到：", what)
			return
		}
	}
}
