package backup

import (
	"context"
	"errors"
	"net/url"
	"os"
	"regexp"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// hostile 是部署者可能替資料庫設定，而且會改變匯出內容或讓匯出失敗的參數。
var hostile = [][2]string{
	{"quote_all_identifiers", "on"}, {"standard_conforming_strings", "off"}, {"extra_float_digits", "0"},
	{"DateStyle", "SQL, DMY"}, {"IntervalStyle", "sql_standard"}, {"TimeZone", "Asia/Taipei"}, {"bytea_output", "escape"},
	{"client_encoding", "BIG5"}, {"array_nulls", "off"}, {"xmloption", "document"}, {"row_security", "off"},
	{"lc_monetary", "en_US.utf8"}, {"lc_numeric", "en_US.utf8"}, {"search_path", "pg_temp, extensions"},
	{"default_transaction_isolation", "serializable"},
	{"statement_timeout", "20s"}, {"lock_timeout", "10s"}, {"idle_in_transaction_session_timeout", "10s"}, {"transaction_timeout", "50s"},
}

// hostileTo 是 s 的 PostgreSQL 版本接受的 hostile。
func hostileTo(t testing.TB, s *store.Store) [][2]string {
	t.Helper()
	if testdb.StringRules(t, s) {
		return hostile
	}
	return slices.DeleteFunc(slices.Clone(hostile), func(v [2]string) bool { return v[0] == "standard_conforming_strings" })
}

// everyType 是一張用到各種型別的資料表，內容都是換了設定就會印成別的樣子的值。
func everyType(t testing.TB, s *store.Store) {
	t.Helper()
	testdb.User(t, s, "u1")
	testdb.Exec(t, s, `CREATE TABLE zz_types (at timestamptz, day date, clock timetz, exact double precision, short real, span interval, raw bytea, price money,
		list text[], days date[], "select" text DEFAULT 'a\b' CHECK ("select" <> 'x\y'), UNIQUE (day), CHECK (at > '2020-01-01 00:00:00+08'), CHECK (lower("select") = 'a\b''c 🙂'))`)
	testdb.Exec(t, s, `CREATE INDEX zz_types_lower ON zz_types USING btree (lower("select") COLLATE "C" text_pattern_ops DESC) WHERE span IS NOT NULL`)
	testdb.Exec(t, s, `INSERT INTO zz_types VALUES ('2026-02-01 03:04:05.678901+00', '2026-02-03', '03:04:05+05:30', 0.1234567890123456, 0.12345679,
		'1 day -2 hours', '\x00ff5c', 1234.56, ARRAY[NULL, 'NULL', 'a"b\c'], ARRAY['2026-02-03']::date[], 'a\b''c 🙂')`)
}

var createdAt = regexp.MustCompile(`-- created_at: .*`)

func exported(t testing.TB, s *Service) string {
	t.Helper()
	return createdAt.ReplaceAllString(dumpText(t, s, SQLOptions{LimitSize: true}), "")
}

func setDatabase(t testing.TB, s *store.Store, who string, settings ...[2]string) {
	t.Helper()
	for _, v := range settings {
		value := "'" + v[1] + "'"
		if v[0] == "search_path" { // 清單要分開寫，否則會當成一個名稱
			value = v[1]
		}
		testdb.Exec(t, s, `ALTER `+who+` SET `+ident(v[0])+` = `+value)
	}
}

func databaseName(s *store.Store) string { return ident(s.Pool.Config().ConnConfig.Database) }

// 每一項設定都不能改變匯出的內容。小數少了最後幾位時仍然匯得出來，也還原得回去，只有逐字比對才看得出來。
func TestSettingsDoNotChangeBackup(t *testing.T) {
	t.Parallel()
	db := testdb.New(t)
	everyType(t, db)
	want := exported(t, newService(t, db, nil))
	for _, precise := range []string{"0.1234567890123456", "0.12345679", "'2026-02-01 03:04:05.678901+00'", "'2026-02-03'", `'\x00ff5c'`, "'1 day -02:00:00'", `{NULL,"NULL","a\"b\\c"}`} {
		if !strings.Contains(want, precise) {
			t.Errorf("備份裡沒有 %s", precise)
		}
	}
	plain := testdb.NewSize(t, 1) // 用另一個資料庫的連線改設定，不受設定影響
	who := "DATABASE " + databaseName(db)
	for _, setting := range hostileTo(t, plain) {
		setDatabase(t, plain, who, setting)
		db.Pool.Reset() // 設定只對新的連線有效
		if got := exported(t, newService(t, db, nil)); got != want {
			t.Errorf("%s = %s 改變了匯出的內容：\n%s", setting[0], setting[1], got[strings.Index(got, `CREATE TABLE "zz_types"`):])
		}
		testdb.Exec(t, plain, "ALTER "+who+" RESET ALL")
	}
}

// 設定可能來自資料庫、角色或連線字串。三種都要能匯出，也能把匯出的檔案還原成相同的內容。
func TestBackupUnderDeployerSettings(t *testing.T) {
	t.Parallel()
	for _, from := range []string{"資料庫", "角色", "連線字串"} {
		t.Run(from, func(t *testing.T) {
			t.Parallel()
			plain := testdb.New(t)
			everyType(t, plain)
			before, shape := contents(t, plain), structure(t, plain)
			want := exported(t, newService(t, plain, nil))
			address := databaseURL(plain)
			who := "DATABASE " + databaseName(plain)
			switch from {
			case "資料庫":
				setDatabase(t, plain, who, hostileTo(t, plain)...)
			case "角色": // 只限這個測試的資料庫，刪除資料庫時一起移除。其他測試也用同一個角色
				who = "ROLE CURRENT_USER IN " + who
				setDatabase(t, plain, who, hostileTo(t, plain)...)
			case "連線字串":
				var options []string
				for _, v := range hostileTo(t, plain) {
					options = append(options, "-c "+v[0]+"="+strings.ReplaceAll(v[1], " ", `\ `))
				}
				address += "?options=" + url.PathEscape(strings.Join(options, " "))
			}
			db, err := store.OpenTimeout(t.Context(), address, 4, time.Minute)
			if err != nil {
				t.Fatal(err)
			}
			t.Cleanup(db.Pool.Close)
			if got := testdb.One[string](t, db, "SELECT current_setting('extra_float_digits') || current_setting('quote_all_identifiers')"); got != "0on" {
				t.Fatal("設定沒有生效：", got)
			}
			service := newService(t, db, map[string]string{"DATABASE_URL": address})
			if got := exported(t, service); got != want {
				t.Error("匯出的內容不同")
			}
			file := openFile(t, writeArchive(t, service))
			testdb.Exec(t, plain, "DELETE FROM public.zz_types")
			if err := service.WithRestoreLock(t.Context(), func(ctx context.Context) error {
				return service.RestoreSQL(ctx, file, RestoreOptions{})
			}); err != nil {
				t.Fatal("還原失敗：", err)
			}
			// plain 閒置太久會換成新的連線，也套用到這些設定，所以比對前先恢復。
			testdb.Exec(t, plain, "ALTER "+who+" RESET ALL")
			plain.Pool.Reset()
			diff(t, "還原後", contents(t, plain), before)
			if structure(t, plain) != shape {
				t.Error("還原後結構不同")
			}
		})
	}
}

// 固定的設定只到交易結束。連線池代理會把同一條連線交給別人，不能留下來。
func TestPinnedSettingsEndWithTransaction(t *testing.T) {
	t.Parallel()
	s := testdb.NewSize(t, 1)
	setDatabase(t, s, "DATABASE "+databaseName(s), hostileTo(t, s)...)
	s.Pool.Reset()
	const all = "SELECT string_agg(name || '=' || setting, ' ' ORDER BY name) FROM pg_settings WHERE name <> 'transaction_isolation'"
	before := testdb.One[string](t, s, all)
	pid := testdb.One[int](t, s, "SELECT pg_backend_pid()")
	for _, commit := range []bool{true, false} {
		tx, err := s.Pool.Begin(t.Context())
		if err != nil {
			t.Fatal(err)
		}
		defer func() { _ = tx.Rollback(context.Background()) }() // 中途失敗時才用得到
		if err := pin(t.Context(), tx); err != nil {
			t.Fatal(err)
		}
		for _, setting := range pinned {
			var got string
			err := tx.QueryRow(t.Context(), "SELECT setting FROM pg_settings WHERE name = $1", setting[0]).Scan(&got)
			if old := errors.Is(err, pgx.ErrNoRows) && setting[0] == "transaction_timeout"; !old && (err != nil || got != setting[1]) {
				t.Errorf("%s 是 %q，應為 %q（%v）", setting[0], got, setting[1], err)
			}
		}
		end := tx.Rollback
		if commit {
			end = tx.Commit
		}
		if err := end(t.Context()); err != nil {
			t.Fatal(err)
		}
		if after := testdb.One[string](t, s, all); after != before || testdb.One[int](t, s, "SELECT pg_backend_pid()") != pid {
			t.Errorf("交易結束後設定不同：\n%s\n%s", after, before)
		}
	}
}

// 部署者限制交易閒置的時間時，持有還原鎖的連線與匯出快照的連線都不能中途被切斷。
func TestIdleLimitDoesNotDropLock(t *testing.T) {
	t.Parallel()
	db := testdb.New(t)
	r := newResticSite(t, db, nil)
	r.seed()
	setDatabase(t, db, "DATABASE "+databaseName(db), [2]string{"idle_in_transaction_session_timeout", "300ms"})
	db.Pool.Reset()
	if err := r.s.WithRestoreLock(t.Context(), func(ctx context.Context) error {
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-time.After(time.Second):
			return nil
		}
	}); err != nil {
		t.Error("還原鎖：", err)
	}
	conn, err := r.s.maintenanceConn(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = conn.Close(context.Background()) }()
	slow := func() func() { time.Sleep(time.Second); return func() {} }
	if _, _, err := r.s.captureDatabase(t.Context(), conn, slow, t.TempDir()); err != nil {
		t.Error("匯出快照：", err)
	}
}

// 部署者把預設的隔離層級改成 repeatable read 時，還原前的副本仍要包含等鎖期間寫入的資料。
func TestCopyIncludesWritesBeforeLock(t *testing.T) {
	t.Parallel()
	db := testdb.New(t)
	prepareNote(t, db)
	s := newService(t, db, nil)
	source := SQLText(dumpText(t, s, SQLOptions{}))
	setDatabase(t, db, "DATABASE "+databaseName(db), [2]string{"default_transaction_isolation", "repeatable read"})
	db.Pool.Reset()
	writer, err := db.Pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = writer.Rollback(context.Background()) }()
	if _, err := writer.Exec(t.Context(), "INSERT INTO fixture VALUES ('late')"); err != nil {
		t.Fatal(err)
	}
	seen, done := 0, make(chan error, 1)
	go func() {
		done <- s.RestoreSQL(t.Context(), source, RestoreOptions{BeforeApply: func(ctx context.Context, tx pgx.Tx, _ []string) error {
			return tx.QueryRow(ctx, "SELECT count(*) FROM fixture").Scan(&seen)
		}})
	}()
	waitFor(t, "還原等待資料表的鎖", func() bool { return testdb.Waiting(t, db) > 0 })
	if err := writer.Commit(t.Context()); err != nil {
		t.Fatal(err)
	}
	if err := <-done; err != nil || seen != 2 {
		t.Errorf("副本看到 %d 筆，應為 2 筆（%v）", seen, err)
	}
}

// 資料庫是唯讀時照樣可以匯出。還原會在動手以前拒絕並說明，不會替部署者改成可以寫入。
func TestReadOnlyDatabase(t *testing.T) {
	t.Parallel()
	db := testdb.New(t)
	prepareNote(t, db)
	h := newSite(t, db, nil)
	archive, err := os.ReadFile(writeArchive(t, h.s))
	if err != nil {
		t.Fatal(err)
	}
	setDatabase(t, db, "DATABASE "+databaseName(db), [2]string{"default_transaction_read_only", "on"})
	db.Pool.Reset()
	if w := h.json("super", "POST", "/api/database/export", phraseBody); w.Code != 200 || w.Body.Len() == 0 {
		t.Errorf("匯出得到 %d %.200s", w.Code, w.Body)
	}
	want(t, "還原", h.do(upload(t, archive, testPhrase), "super"), 503, "database_read_only")
	if h.note() != "original" || len(h.copies()) != 0 {
		t.Error("不能留下副本或改變資料")
	}
}
