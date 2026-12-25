package accounts

import (
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 1,700 筆交易、5 個帳戶，查詢 60 個月。
//
//	go test -run '^$' -bench . ./internal/accounts
func BenchmarkHistory(b *testing.B) {
	s := testdb.New(b)
	testdb.User(b, s, "u")
	testdb.Exec(b, s, `INSERT INTO accounts (id, user_id, name, category, currency, created_at) SELECT 'a' || n, 'u', '帳戶', 'bank', CASE WHEN n = 1 THEN 'USD' ELSE 'TWD' END, '2020-01-01' FROM generate_series(1, 5) n`)
	testdb.Exec(b, s, `INSERT INTO transactions (id, user_id, type, amount, currency, original_amount, date, account_id)
		SELECT 't' || n, 'u', CASE WHEN n % 5 = 0 THEN 'income' ELSE 'expense' END, n % 997 + 0.25, 'TWD', 0, to_char(date '2026-12-23' - n, 'YYYY-MM-DD'), 'a' || (n % 5 + 1) FROM generate_series(1, 1700) n`)
	testdb.Exec(b, s, "ANALYZE")
	a := testapi.New(b, s, Register)
	for b.Loop() {
		if w := a.Do("u", "GET", "/api/accounts/a1/history?months=60", ""); w.Code != 200 {
			b.Fatal(w.Code, w.Body)
		}
	}
}
