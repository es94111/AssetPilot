package userdata_test

import (
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/testapp"
	"github.com/es94111/AssetPilot/server/internal/testdb"
	"github.com/es94111/AssetPilot/server/internal/userdefaults"
)

// 新帳號一開始就有預設分類。還原別處的備份時沿用同名的分類，記帳、預算與週期都要改掛過去；自己加的分類照樣補上。
func TestRestoreReusesSameCategories(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	a := testapp.New(t, s, testapp.Options{})
	for _, id := range []string{"old", "new"} {
		testapp.User(t, s, id, "")
		if err := s.InTx(t.Context(), func(tx pgx.Tx) error { return userdefaults.Create(t.Context(), tx, id, testapp.Now) }); err != nil {
			t.Fatal(err)
		}
	}
	food := testdb.One[string](t, s, "SELECT id FROM categories WHERE user_id = 'old' AND name = '餐飲' AND parent_id = ''")
	account := testdb.One[string](t, s, "SELECT id FROM accounts WHERE user_id = 'old' LIMIT 1")
	testdb.Exec(t, s, "INSERT INTO categories (id, user_id, name, type, color, is_default, sort_order, parent_id) VALUES ('mine', 'old', '寵物零食', 'expense', '#111111', 0, 99, $1)", food)
	testdb.Exec(t, s, "INSERT INTO transactions (id, user_id, type, amount, date, category_id, account_id) VALUES ('t1', 'old', 'expense', 100, '2026-12-01', $1, $2), ('t2', 'old', 'expense', 50, '2026-12-02', 'mine', $2)", food, account)
	testdb.Exec(t, s, "INSERT INTO budgets (id, user_id, category_id, amount, year_month) VALUES ('b1', 'old', $1, 9000, '2026-12')", food)
	testdb.Exec(t, s, "INSERT INTO recurring (id, user_id, type, amount, category_id, account_id, frequency, start_date) VALUES ('r1', 'old', 'expense', 300, $1, $2, 'monthly', '2026-12-01')", food, account)
	z := a.Do("old", "GET", bundlePath, nil)
	for _, table := range []string{"transactions", "budgets", "recurring", "categories", "accounts"} { // 換到另一個站
		testdb.Exec(t, s, "DELETE FROM "+table+" WHERE user_id = 'old'")
	}
	for range 2 { // 再還原一次也不會變多
		if w := a.Do("new", "POST", bundlePath, z.Body.Bytes()); w.Code != 200 {
			t.Fatalf("%d %s", w.Code, w.Body)
		}
	}
	got := testdb.One[string](t, s, `SELECT string_agg(x, ' ' ORDER BY x) FROM (
		SELECT t.id || '=' || c.name || '/' || c.user_id AS x FROM transactions t JOIN categories c ON c.id = t.category_id WHERE t.user_id = 'new'
		UNION ALL SELECT b.id || '=' || c.name || '/' || c.user_id FROM budgets b JOIN categories c ON c.id = b.category_id WHERE b.user_id = 'new'
		UNION ALL SELECT r.id || '=' || c.name || '/' || c.user_id FROM recurring r JOIN categories c ON c.id = r.category_id WHERE r.user_id = 'new'
		UNION ALL SELECT 'mine 在 ' || p.name || '/' || p.user_id FROM categories c JOIN categories p ON p.id = c.parent_id WHERE c.id = 'mine') y`)
	if got != "b1=餐飲/new mine 在 餐飲/new r1=餐飲/new t1=餐飲/new t2=寵物零食/new" {
		t.Error(got)
	}
	if n := testdb.One[int](t, s, "SELECT count(*) FROM categories WHERE user_id = 'new'"); n != 66 {
		t.Errorf("分類有 %d 個，應為原本 65 個加上自己的 1 個", n)
	}
}
