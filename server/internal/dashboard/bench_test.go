package dashboard_test

import (
	"testing"

	"github.com/es94111/AssetPilot/server/internal/dashboard"
	"github.com/es94111/AssetPilot/server/internal/reports"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 1 萬筆交易時的耗時。year 分散在一年，month 全部在本月。
//
//	go test -run '^$' -bench . ./internal/dashboard
func BenchmarkRequests(b *testing.B) {
	for name, days := range map[string]int{"year": 365, "month": 23} {
		b.Run(name, func(b *testing.B) {
			s := testdb.New(b)
			testdb.User(b, s, "u")
			testdb.Exec(b, s, `INSERT INTO categories (id, user_id, name, type, parent_id)
				SELECT 'c' || n, 'u', '分類' || n, CASE WHEN n % 5 = 0 THEN 'income' ELSE 'expense' END, CASE WHEN n > 10 THEN 'c' || (n % 10 + 1) END FROM generate_series(1, 60) n`)
			testdb.Exec(b, s, `INSERT INTO accounts (id, user_id, name, category, currency) SELECT 'a' || n, 'u', '帳戶' || n, 'bank', CASE WHEN n = 1 THEN 'USD' ELSE 'TWD' END FROM generate_series(1, 5) n`)
			testdb.Exec(b, s, `INSERT INTO transactions (id, user_id, type, amount, currency, original_amount, date, category_id, account_id, created_at)
				SELECT 't' || n, 'u', CASE WHEN n % 5 = 0 THEN 'income' ELSE 'expense' END, n % 997 + 0.25, 'TWD', 0,
				       to_char(date '2026-12-23' - (n % $1::int), 'YYYY-MM-DD'), 'c' || (n % 60 + 1), 'a' || (n % 5 + 1), n FROM generate_series(1, 10000) n`, days)
			testdb.Exec(b, s, `ANALYZE`)
			a := testapi.New(b, s, dashboard.Register, reports.Register)
			for path, target := range map[string]string{
				"dashboard": "/api/dashboard", "reports": "/api/reports?from=2026-01-01&to=2026-12-31", "infoBoard": "/api/reports?include=infoBoard",
			} {
				b.Run(path, func(b *testing.B) {
					for b.Loop() {
						if w := a.Do("u", "GET", target, ""); w.Code != 200 {
							b.Fatal(w.Code, w.Body)
						}
					}
				})
			}
		})
	}
}
