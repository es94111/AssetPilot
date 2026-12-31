package userdata_test

import (
	"fmt"
	"net/http/httptest"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapp"
	"github.com/es94111/AssetPilot/server/internal/testdb"
	"github.com/es94111/AssetPilot/server/internal/userdefaults"
)

// newUser 建立一個有預設分類的新帳號，回傳它的「餐飲」。
func newUser(t *testing.T, s *store.Store, id string) (food string) {
	t.Helper()
	testapp.User(t, s, id, "")
	if err := s.InTx(t.Context(), func(tx pgx.Tx) error { return userdefaults.Create(t.Context(), tx, id, testapp.Now) }); err != nil {
		t.Fatal(err)
	}
	return testdb.One[string](t, s, "SELECT id FROM categories WHERE user_id = $1 AND name = '餐飲' AND parent_id = ''", id)
}

// moveOut 匯出一個帳號再清空，像是換到另一個站。
func moveOut(t *testing.T, s *store.Store, a *testapp.App, user string) []byte {
	t.Helper()
	z := a.Do(user, "GET", bundlePath, nil).Body.Bytes()
	for _, table := range []string{"expense_invoice_items", "expense_invoices", "transactions", "budgets", "recurring", "categories", "accounts"} {
		testdb.Exec(t, s, "DELETE FROM "+table+" WHERE user_id = $1", user)
	}
	return z
}

// 新帳號一開始就有預設分類。還原別處的備份時沿用同名的分類，記帳、預算與週期都要改掛過去；自己加的分類照樣補上。
func TestRestoreReusesSameCategories(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	a := testapp.New(t, s, testapp.Options{})
	food := newUser(t, s, "old")
	newUser(t, s, "new")
	account := testdb.One[string](t, s, "SELECT id FROM accounts WHERE user_id = 'old' LIMIT 1")
	testdb.Exec(t, s, "INSERT INTO categories (id, user_id, name, type, color, is_default, sort_order, parent_id) VALUES ('mine', 'old', '寵物零食', 'expense', '#111111', 0, 99, $1)", food)
	testdb.Exec(t, s, "INSERT INTO transactions (id, user_id, type, amount, date, category_id, account_id) VALUES ('t1', 'old', 'expense', 100, '2026-12-01', $1, $2), ('t2', 'old', 'expense', 50, '2026-12-02', 'mine', $2)", food, account)
	testdb.Exec(t, s, "INSERT INTO budgets (id, user_id, category_id, amount, year_month) VALUES ('b1', 'old', $1, 9000, '2026-12')", food)
	testdb.Exec(t, s, "INSERT INTO recurring (id, user_id, type, amount, category_id, account_id, frequency, start_date) VALUES ('r1', 'old', 'expense', 300, $1, $2, 'monthly', '2026-12-01')", food, account)
	testdb.Exec(t, s, `INSERT INTO expense_invoices (id, user_id, invoice_number, issue_date, issued_at, period, seller_name, seller_id, invoice_total, details_discount_total, allocation_method)
		VALUES ('i1', 'old', 'AB00000042', '2026-12-01', '', '', '店', '1', 60, '0', 'proportional')`)
	testdb.Exec(t, s, "INSERT INTO expense_invoice_items (id, user_id, invoice_id, position, name, subtotal, adjusted_subtotal, category_id) VALUES ('n1', 'old', 'i1', 0, '咖啡', '60', '60', $1)", food)
	z := moveOut(t, s, a, "old")
	for range 2 { // 再還原一次也不會變多
		if w := a.Do("new", "POST", bundlePath, z); w.Code != 200 {
			t.Fatalf("%d %s", w.Code, w.Body)
		}
	}
	got := testdb.One[string](t, s, `SELECT string_agg(x, ' ' ORDER BY x) FROM (
		SELECT t.id || '=' || c.name || '/' || c.user_id AS x FROM transactions t JOIN categories c ON c.id = t.category_id WHERE t.user_id = 'new'
		UNION ALL SELECT b.id || '=' || c.name || '/' || c.user_id FROM budgets b JOIN categories c ON c.id = b.category_id WHERE b.user_id = 'new'
		UNION ALL SELECT r.id || '=' || c.name || '/' || c.user_id FROM recurring r JOIN categories c ON c.id = r.category_id WHERE r.user_id = 'new'
		UNION ALL SELECT n.id || '=' || c.name || '/' || c.user_id FROM expense_invoice_items n JOIN categories c ON c.id = n.category_id WHERE n.user_id = 'new'
		UNION ALL SELECT 'mine 在 ' || p.name || '/' || p.user_id FROM categories c JOIN categories p ON p.id = c.parent_id WHERE c.id = 'mine') y`)
	if got != "b1=餐飲/new mine 在 餐飲/new n1=餐飲/new r1=餐飲/new t1=餐飲/new t2=寵物零食/new" {
		t.Error(got)
	}
	if n := testdb.One[int](t, s, "SELECT count(*) FROM categories WHERE user_id = 'new'"); n != 66 {
		t.Errorf("分類有 %d 個，應為原本 65 個加上自己的 1 個", n)
	}
}

// 新帳號已經設過這個月的預算。分類合併成一個之後，預算也只能有一筆，不然同一筆支出會算兩次。
func TestRestoreKeepsOneBudget(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	a := testapp.New(t, s, testapp.Options{})
	old, fresh := newUser(t, s, "old"), newUser(t, s, "new")
	testdb.Exec(t, s, "INSERT INTO categories (id, user_id, name, type, parent_id) VALUES ('twin', 'old', '餐飲', 'expense', '')") // v8.5.0 還原過別的備份就會有兩個
	testdb.Exec(t, s, `INSERT INTO budgets (id, user_id, category_id, amount, year_month) VALUES
		('dec', 'old', $1, 9000, '2026-12'), ('nov', 'old', $1, 8000, '2026-11'), ('oct', 'old', $1, 7000, '2026-10'), ('oct-twin', 'old', 'twin', 7500, '2026-10'),
		('total', 'old', NULL, 30000, '2026-12'), ('blank', 'old', NULL, 1, ''), ('blank2', 'old', NULL, 2, '')`, old)
	z := moveOut(t, s, a, "old")
	for _, body := range []map[string]any{{"amount": 5000, "yearMonth": "2026-12", "categoryId": fresh}, {"amount": 20000, "yearMonth": "2026-12"}} {
		if w := a.Do("new", "POST", "/api/budgets", body); w.Code != 200 {
			t.Fatalf("%d %s", w.Code, w.Body)
		}
	}
	for _, added := range []int{4, 0} { // 兩筆沒有月份的、11 月，和 10 月的其中一筆。再還原一次不會變多
		code, got := restore(t, a, "new", "", z)
		if want := "。有 3 筆預算沒有加上，因為同一個月份、同一個分類已經設過，沿用目前的金額"; code != 200 || !strings.HasSuffix(got.Message, want) {
			t.Errorf("%d %s", code, got.Message)
		}
		if b := got.PerTable["budgets"]; b["inserted"] != added || b["skipped"] != 7-added || b["kept"] != 3 {
			t.Errorf("新增應為 %d 筆，得到 %v", added, b)
		}
	}
	got := query(t, s, "SELECT b.year_month || ' ' || COALESCE(c.name, '總預算') || ' ' || CASE WHEN b.year_month = '2026-10' THEN 'x' ELSE b.amount::text END FROM budgets b LEFT JOIN categories c ON c.id = b.category_id WHERE b.user_id = 'new' AND b.year_month <> '' ORDER BY 1")
	if want := []string{"2026-10 餐飲 x", "2026-11 餐飲 8000", "2026-12 總預算 20000", "2026-12 餐飲 5000"}; !slices.Equal(got, want) {
		t.Errorf("得到 %q，應為 %q", got, want)
	}
}

// 已經在目前帳本裡的分類不能換成另一個同名的，不然再還原一次時，後來的交易會跑到別的分類。
func TestRestoreLeavesKnownCategories(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	a := testapp.New(t, s, testapp.Options{})
	newUser(t, s, "u")
	testdb.Exec(t, s, "INSERT INTO categories (id, user_id, name, type, sort_order, parent_id) VALUES ('twin', 'u', '餐飲', 'expense', 999, '')")
	testdb.Exec(t, s, "INSERT INTO transactions (id, user_id, type, amount, date, category_id) VALUES ('t', 'u', 'expense', 100, '2026-12-01', 'twin')")
	z := a.Do("u", "GET", bundlePath, nil).Body.Bytes()
	testdb.Exec(t, s, "DELETE FROM transactions")
	if w := a.Do("u", "POST", bundlePath, z); w.Code != 200 {
		t.Fatalf("%d %s", w.Code, w.Body)
	}
	if got := testdb.One[string](t, s, "SELECT category_id FROM transactions WHERE id = 't'"); got != "twin" {
		t.Errorf("掛到 %s", got)
	}
}

// 還原已經看過「這個月還沒有預算」、還沒寫完時，同一個人剛好新增同一格：不能留下兩筆，不然已使用的金額會算兩次。
func TestBudgetAddedDuringRestore(t *testing.T) {
	s := testdb.NewSize(t, 12)
	a := testapp.New(t, s, testapp.Options{})
	food := newUser(t, s, "old")
	testdb.Exec(t, s, "INSERT INTO budgets (id, user_id, category_id, amount, year_month) VALUES ('b1', 'old', $1, 9000, '2026-12')", food)
	z := moveOut(t, s, a, "old")
	food = newUser(t, s, "new")
	restore := a.Request("new", "POST", bundlePath, z)
	add := a.Request("new", "POST", "/api/budgets", map[string]any{"amount": 5000, "yearMonth": "2026-12", "categoryId": food})
	gate, err := s.Pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = gate.Rollback(t.Context()) }()
	if _, err := gate.Exec(t.Context(), "LOCK TABLE budgets IN SHARE MODE"); err != nil {
		t.Fatal(err)
	}
	var both sync.WaitGroup
	restored, added := httptest.NewRecorder(), httptest.NewRecorder()
	both.Go(func() { a.Handler.ServeHTTP(restored, restore) })
	waiting := func(n int) {
		for testdb.Waiting(t, s) < n {
			time.Sleep(5 * time.Millisecond)
		}
	}
	waiting(1) // 還原停在寫入預算之前
	both.Go(func() { a.Handler.ServeHTTP(added, add) })
	waiting(2)
	if err := gate.Commit(t.Context()); err != nil {
		t.Fatal(err)
	}
	both.Wait()
	if n := testdb.One[int](t, s, "SELECT count(*) FROM budgets WHERE user_id = 'new'"); n != 1 || restored.Code != 200 || added.Code != 409 {
		t.Errorf("還原 %d，新增 %d %s，這一格有 %d 筆", restored.Code, added.Code, added.Body, n)
	}
}

// 分類的名稱與標籤的識別碼都是備份檔寫的。很小的上傳可以解開成很多很長的文字，不能一直留在記憶體。
func TestRestoreForgetsLongText(t *testing.T) {
	s := testdb.New(t)
	testapp.User(t, s, "u", "")
	testdb.Exec(t, s, "INSERT INTO categories (id, user_id, name, type) VALUES ('c', 'u', '餐飲', 'expense')")
	testdb.Exec(t, s, "INSERT INTO transaction_tags (id, user_id, name, name_key, created_at, updated_at) VALUES ('g', 'u', '旅行', '旅行', 1, 1)")
	a := testapp.New(t, s, testapp.Options{})
	a.Token("u")
	rows := func(head, filler, tail, end string) string { // 每一列都不同，最後一列不合規定，整份就不會寫入
		var b strings.Builder
		for i := range 300 {
			fmt.Fprintf(&b, "%s%s%s,", fmt.Sprintf(head, i), strings.Repeat(filler, 1_000_000), tail)
		}
		return "[" + b.String() + end + "]"
	}
	const badCategory = `{"id":"last","type":"expense"}` // 沒有名稱。類型寫錯在舊的資料庫結構不會被拒絕
	for name, z := range map[string][]byte{
		"分類名稱":     makeZip(t, entry{"manifest.json", manifest}, entry{"data/categories.json", rows(`{"id":"same","type":"expense","parent_id":"","name":"%d`, "x", `"}`, badCategory)}),
		"名稱後面很多空白": makeZip(t, entry{"manifest.json", manifest}, entry{"data/categories.json", rows(`{"id":"same%d","type":"expense","parent_id":"","name":"餐飲`, " ", `"}`, badCategory)}),
		"父分類":      makeZip(t, entry{"manifest.json", manifest}, entry{"data/categories.json", rows(`{"id":"same","type":"expense","name":"餐飲","parent_id":"%d`, "x", `"}`, badCategory)}),
		"標籤":       makeZip(t, entry{"manifest.json", manifest}, entry{"data/transaction_tags.json", rows(`{"name":"旅行","name_key":"旅行","created_at":1,"updated_at":1,"id":"%d`, "x", `"}`, `{"id":"last","name":"y","created_at":"bad"}`)}),
	} {
		t.Run(name, func(t *testing.T) {
			code := 0
			used := peak(func() { code = a.Do("u", "POST", bundlePath, z).Code })
			if code != 400 || used > 64 {
				t.Errorf("上傳 %d KB，回應 %d，記憶體增加 %d MiB", len(z)>>10, code, used)
			}
		})
	}
}
