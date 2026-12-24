package app

import (
	"context"
	"fmt"
	"maps"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/noderef"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 兩個副本共用一個資料庫，更新時可能同時啟動。

// empty 是還沒有任何資料表的資料庫。
func empty(t *testing.T) *store.Store {
	s := testdb.New(t)
	testdb.Exec(t, s, "DROP SCHEMA public CASCADE")
	testdb.Exec(t, s, "CREATE SCHEMA public")
	return s
}

// v618 是 v6 用過的正式站資料庫：舊結構，加上 v6 啟動時補的資料。
func v618(t *testing.T) *store.Store {
	s := testdb.NewLegacy(t, 5)
	initNode(t, s)
	return s
}

// initNode 執行一次 v6 的啟動程序。
func initNode(t *testing.T, s *store.Store) {
	t.Helper()
	c := s.Pool.Config().ConnConfig
	ctx, cancel := context.WithTimeout(t.Context(), 2*time.Minute)
	defer cancel()
	cmd := noderef.Command(t, ctx, "init-db.mjs")
	cmd.Env = []string{
		"PATH=" + os.Getenv("PATH"), "NODE_ENV=test", "ENV_PATH=" + filepath.Join(t.TempDir(), ".env"), "JWT_SECRET=synthetic-only", "API_TOKEN_ENCRYPTION_KEY=synthetic-only",
		fmt.Sprintf("DATABASE_URL=postgres://%s:%s@%s:%d/%s", c.User, c.Password, c.Host, c.Port, c.Database),
	}
	if out, err := cmd.CombinedOutput(); err != nil {
		t.Fatalf("v6 不能啟動：%v\n%s", err, out)
	}
}

// together 讓兩個副本同時做啟動檢查。
func together(t *testing.T, s *store.Store) (a, b *App) {
	t.Helper()
	a, b = start(t, "", s, map[string]string{"GO_ROUTES": "all"}), start(t, "", s, map[string]string{"GO_ROUTES": "all"})
	errs := make([]error, 2)
	testdb.Together(2, func(i int) { errs[i] = []*App{a, b}[i].Check(t.Context()) })
	for i, err := range errs {
		if err != nil {
			t.Fatalf("第 %d 個副本停止了：%v", i+1, err)
		}
	}
	return a, b
}

// everyRow 是每張表的列數與內容摘要，不含 v7 自己的版本紀錄。
func everyRow(t *testing.T, s *store.Store) map[string]string {
	t.Helper()
	rows, err := s.Pool.Query(t.Context(), "SELECT relname::text FROM pg_class WHERE relnamespace = 'public'::regnamespace AND relkind = 'r' AND NOT starts_with(relname, 'assetpilot_migration_')")
	if err != nil {
		t.Fatal(err)
	}
	var names []string
	for rows.Next() {
		var name string
		if err := rows.Scan(&name); err != nil {
			t.Fatal(err)
		}
		names = append(names, name)
	}
	out := map[string]string{}
	for _, name := range names {
		out[name] = testdb.One[string](t, s, `SELECT count(*) || ' ' || md5(coalesce(string_agg(x::text, '|' ORDER BY x::text), '')) FROM "`+name+`" x`)
	}
	return out
}

func TestReplicasStartTogether(t *testing.T) {
	t.Parallel()
	for name, open := range map[string]func(*testing.T) *store.Store{"空的資料庫": empty, "v6 用過的舊結構": v618} {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			for range 3 {
				s := open(t)
				a, b := together(t, s)
				testdb.User(t, s, "u1")
				token := signIn(t, a, "u1")
				for i, x := range []*App{a, b} {
					if w := get(x, "/api/accounts/app-test", token); w.Code != 200 {
						t.Errorf("第 %d 個副本：%d %s", i+1, w.Code, w.Body)
					}
				}
			}
		})
	}
}

// 升級、退回 v6、再升級一次。兩個副本都要能啟動，資料與結構不變。
func TestReplicasUpgradeRollbackUpgrade(t *testing.T) {
	t.Parallel()
	s := v618(t)
	testdb.User(t, s, "u1")
	testdb.Exec(t, s, `INSERT INTO accounts (id, user_id, name, initial_balance, currency, icon, exclude_from_total, linked_bank_id, updated_at, account_type, created_at)
		VALUES ('a1', 'u1', '現金', '100.25', 'TWD', 'x', 0, NULL, 1766548800123, '現金', '2026-01-01')`)
	initNode(t, s)
	objects := func() string {
		list, err := store.SchemaObjects(t.Context(), s.Pool)
		if err != nil {
			t.Fatal(err)
		}
		return strings.Join(slices.DeleteFunc(strings.Split(store.SchemaFingerprint(list), "\n"), func(l string) bool { return strings.Contains(l, "assetpilot_migration_") }), "\n")
	}
	rows, structure := everyRow(t, s), objects()
	same := func(step string) {
		t.Helper()
		if objects() != structure {
			t.Errorf("%s之後結構變了", step)
		}
		for name, now := range everyRow(t, s) {
			if now != rows[name] {
				t.Errorf("%s之後 %s 變了：%q → %q", step, name, rows[name], now)
			}
		}
	}
	a, b := together(t, s)
	same("升級")
	_, _ = a.Close(t.Context()), b.Close(t.Context())
	initNode(t, s)
	same("退回 v6")
	together(t, s)
	same("再升級")
}

// 還原只會讓處理它的副本暫停。另一個副本之後也要能正常讀取。
//
// 還原成不同結構的備份時，另一個副本的每條連線會各失敗一次再恢復，見 README「同時執行多個副本」。
func TestReplicasAfterRestore(t *testing.T) {
	t.Parallel()
	s := v618(t)
	data := t.TempDir()
	env := map[string]string{"ENV_PATH": filepath.Join(data, ".env"), "API_TOKEN_ENCRYPTION_KEY": strings.Repeat("0", 64)}
	a, token, _ := boss(t, s, env)
	all := maps.Clone(env)
	all["GO_ROUTES"] = "all"
	b := start(t, "", s, all)
	if err := b.Check(t.Context()); err != nil {
		t.Fatal(err)
	}
	paths := []string{"/api/accounts", "/api/categories", "/api/transactions", "/api/budgets", "/api/recurring", "/api/stocks", "/api/user/settings",
		"/api/stock-settings", "/api/exchange-rates", "/api/dashboard", "/api/tags", "/api/admin/users"}
	read := func() map[string]int {
		out := map[string]int{}
		for _, path := range paths {
			out[path] = get(b, path, token).Code
		}
		return out
	}
	for range 20 { // 讓每一條連線都記住查詢計畫
		read()
	}
	before := read()
	if code, reply := importBackup(t, a, exportSQL(t, a), token); code != 200 {
		t.Fatal(code, reply)
	}
	for range 10 {
		if after := read(); !maps.Equal(after, before) {
			t.Fatalf("還原後另一個副本的結果變了：\n%v\n%v", before, after)
		}
	}
}
