package categories_test

import (
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/categories"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 只算直接記在這個分類的交易，手續費也算一筆，和交易頁的筆數、能不能刪除的判斷相同。沒有 usage=1 時不變。
func TestUsage(t *testing.T) {
	s, a := setup(t)
	seed(t, s, "food", "餐飲", "expense", "", 1)
	seed(t, s, "lunch", "午餐", "expense", "food", 2)
	seed(t, s, "car", "交通", "expense", "", 3)
	testdb.Exec(t, s, `INSERT INTO transactions (id, user_id, type, amount, currency, twd_amount, date, category_id, linked_id, is_fx_fee)
		SELECT 't' || row_number() OVER (), owner, 'expense', 1, 'TWD', 1, date, category, '', fee FROM (VALUES
		('u', '2025-12-31', 'lunch', 0), ('u', '2026-01-01', 'lunch', 0), ('u', '2026-12-31', 'lunch', 0), ('u', '2027-01-01', 'lunch', 0),
		('u', '2026-12-01', 'food', 0), ('u', '2026-12-01', 'food', 1), ('u', '2026-12-01', '', 0), ('u', '2026-12-01', NULL, 0),
		('other', '2026-12-01', 'car', 0)) AS v(owner, date, category, fee)`)
	row := func(id, name, order, parent, more string) string {
		return `{"id":"` + id + `","name":"` + name + `","type":"expense","color":"#112233","isDefault":false,"sortOrder":` + order + `,"parentId":"` + parent + `"` + more + `}`
	}
	a.Want("u", "GET", "/api/categories?usage=1", "", 200, "["+row("food", "餐飲", "1", "", `,"usedCount":2,"usedThisYear":2`)+
		","+row("lunch", "午餐", "2", "food", `,"usedCount":4,"usedThisYear":2`)+","+row("car", "交通", "3", "", `,"usedCount":0,"usedThisYear":0`)+"]")
	plain := "[" + row("food", "餐飲", "1", "", "") + "," + row("lunch", "午餐", "2", "food", "") + "," + row("car", "交通", "3", "", "") + "]"
	for _, query := range []string{"", "?usage=", "?usage=0", "?usage=true"} {
		a.Want("u", "GET", "/api/categories"+query, "", 200, plain)
	}
	a.Want("other", "GET", "/api/categories?usage=1", "", 200, "[]")
	a.Want("", "GET", "/api/categories?usage=1", "", 401, `{"error":"未登入"}`)
}

// 台北已經是 2027 年，洛杉磯還在 2026 年。共用帳本照帳本的時區，不照看的人的時區。
func TestUsageYearFollowsLedger(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "u")
	testdb.User(t, s, "data")
	testdb.Exec(t, s, `INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, timezone, is_shared, created_at)
		VALUES ('L', '家用', 'u', 'data', 'America/Los_Angeles', 1, 1)`)
	testdb.Exec(t, s, "INSERT INTO ledger_members (ledger_id, user_id, role) VALUES ('L', 'u', 'viewer')")
	for _, owner := range []string{"u", "data"} {
		testdb.Exec(t, s, "INSERT INTO categories (id, user_id, name, type) VALUES ($1 || '-food', $1, '餐飲', 'expense')", owner)
		testdb.Exec(t, s, `INSERT INTO transactions (id, user_id, type, amount, currency, twd_amount, date, category_id)
			SELECT $1 || date, $1, 'expense', 1, 'TWD', 1, date, $1 || '-food' FROM unnest(ARRAY['2026-01-01', '2026-12-31', '2027-01-01']) date`, owner)
	}
	a := testapi.NewAt(t, s, time.Date(2027, 1, 1, 4, 0, 0, 0, time.UTC), categories.Register)
	for _, c := range []struct {
		ledger, id string
		year       int
	}{{"", "u-food", 1}, {"L", "data-food", 2}} {
		w := a.Do("u", "GET", "/api/categories?usage=1", "", "X-Ledger-Id", c.ledger)
		got := testapi.Read[[]struct {
			ID                      string
			UsedCount, UsedThisYear int
		}](t, w, 200)
		if len(got) != 1 || got[0].ID != c.id || got[0].UsedCount != 3 || got[0].UsedThisYear != c.year {
			t.Errorf("帳本 %q 得到 %+v，今年應為 %d 筆", c.ledger, got, c.year)
		}
	}
}

// 一個人五萬筆交易、一百個分類，另外有別人的五萬筆。
//
//	go test -run '^$' -bench . ./internal/categories
func BenchmarkUsage(b *testing.B) {
	s := testdb.New(b)
	for _, owner := range []string{"u", "other"} {
		testdb.User(b, s, owner)
		testdb.Exec(b, s, "INSERT INTO categories (id, user_id, name, type, sort_order) SELECT $1 || n, $1, '分類' || n, 'expense', n FROM generate_series(0, 99) n", owner)
		testdb.Exec(b, s, `INSERT INTO transactions (id, user_id, type, amount, currency, twd_amount, date, category_id, note)
			SELECT $1 || '-' || n, $1, 'expense', 1, 'TWD', 1, to_char(date '2026-12-23' - n / 20, 'YYYY-MM-DD'), $1 || n % 100, repeat('備註', 10) FROM generate_series(1, 50000) n`, owner)
	}
	testdb.Exec(b, s, "ANALYZE")
	a := testapi.New(b, s, categories.Register)
	for _, c := range []struct{ name, query string }{{"沒有筆數", ""}, {"有筆數", "?usage=1"}} {
		b.Run(c.name, func(b *testing.B) {
			for b.Loop() {
				if w := a.Do("u", "GET", "/api/categories"+c.query, ""); w.Code != 200 {
					b.Fatal(w.Code, w.Body)
				}
			}
		})
	}
}
