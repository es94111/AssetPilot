package accounts

import (
	"fmt"
	"math/rand/v2"
	"net/http"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 每個月底的日期，包含閏年、跨年，以及今天剛好是月底。
func TestMonthEnds(t *testing.T) {
	for today, want := range map[string]string{
		"2028-03-31": "[2027-12-31 2028-01-31 2028-02-29]", "2026-03-31": "[2025-12-31 2026-01-31 2026-02-28]",
		"2026-01-01": "[2025-10-31 2025-11-30 2025-12-31]", "2026-12-31": "[2026-09-30 2026-10-31 2026-11-30]",
	} {
		if got, err := MonthEnds(today, 3); err != nil || fmt.Sprint(got) != want {
			t.Errorf("%s 得到 %v（%v），應為 %s", today, got, err, want)
		}
	}
}

func TestHistory(t *testing.T) {
	a := newSite(t) // 台北 2026-08-15
	a.account("jia", "bank", "銀行", 1000, "2026-05-20")
	a.entry("jia", "1", "income", 0.1, "2026-05-31", "bank")
	a.entry("jia", "2", "expense", 0.2, "2026-06-01", "bank")
	a.entry("jia", "3", "transfer_out", 300, "2026-07-31", "bank")
	a.entry("jia", "4", "transfer_in", 50, "2026-08-15", "bank")
	a.entry("jia", "5", "income", 7, "2026-08-16", "bank") // 明天的只算進最後一點，和帳戶頁相同
	point := func(date, balance, twd string) string {
		return `{"date":"` + date + `","balance":` + balance + `,"balanceTwd":` + twd + `}`
	}
	same := func(date, balance string) string { return point(date, balance, balance) }
	twd := func(points string) string { return `{"currency":"TWD","points":[` + points + `]}` }
	all := same("2026-05-31", "1000.1") + "," + same("2026-06-30", "999.9") + "," + same("2026-07-31", "699.9") + "," + same("2026-08-15", "756.9")
	const path = "/api/accounts/bank/history"
	// 5 月 20 日才建立，4 月底以前沒有點。
	for _, query := range []string{"", "?months=x", "?months=12", "?months=60", "?months=999", "?months=5"} {
		a.want(200, twd(all), "GET", path+query, "")
	}
	for _, query := range []string{"?months=1", "?months=0", "?months=-3"} {
		a.want(200, twd(same("2026-08-15", "756.9")), "GET", path+query, "")
	}
	a.want(200, twd(same("2026-07-31", "699.9")+","+same("2026-08-15", "756.9")), "GET", path+"?months=2", "")
	// 匯入比建立日更早的交易時，從那一筆開始。
	a.entry("jia", "0", "income", 5, "2026-04-02", "bank")
	a.want(200, twd(same("2026-04-30", "1005")+","+same("2026-05-31", "1005.1")+","+same("2026-06-30", "1004.9")+","+same("2026-07-31", "704.9")+","+same("2026-08-15", "761.9")), "GET", path, "")

	// 沒有交易的新帳戶只有今天。
	a.account("jia", "new", "現金", 20, "2026-08-02")
	a.want(200, twd(same("2026-08-15", "20")), "GET", "/api/accounts/new/history", "")

	// 外幣：幣別相同用原幣，不同時由台幣換算。約當台幣一律用現在的匯率。
	a.account("jia", "usd", "銀行", 10.005, "2026-06-01", "currency = 'usd'")
	testdb.Exec(t, a.s, "INSERT INTO exchange_rates (user_id, currency, rate_to_twd) VALUES ('jia', 'USD', '30.5')")
	a.entry("jia", "u1", "income", 620, "2026-07-05", "usd", "currency = 'USD'", "original_amount = 20")
	a.entry("jia", "u2", "expense", 100, "2026-08-05", "usd")
	a.want(200, `{"currency":"USD","points":[`+point("2026-06-30", "10.01", "305.31")+","+point("2026-07-31", "30.01", "915.31")+","+point("2026-08-15", "26.73", "815.27")+"]}",
		"GET", "/api/accounts/usd/history", "")
	// 沒有匯率的幣別只有原幣。
	a.account("jia", "krw", "銀行", 5000, "2026-08-01", "currency = 'KRW'")
	a.want(200, `{"currency":"KRW","points":[`+point("2026-08-15", "5000", "null")+"]}", "GET", "/api/accounts/krw/history", "")

	// 別人的帳戶和不存在的帳戶分不出來。
	a.account("yi", "theirs", "銀行", 1, "2026-01-01")
	for _, id := range []string{"theirs", "missing"} {
		a.want(404, `{"error":"NotFound"}`, "GET", "/api/accounts/"+id+"/history", "")
	}
}

// 共用帳本用帳本的時區與資料，檢視者可以看，但看不到成員的個人帳戶。
func TestHistoryShared(t *testing.T) {
	a := newSite(t)
	a.sharedLedger("viewer")
	testdb.Exec(t, a.s, "UPDATE financial_ledgers SET timezone = 'Pacific/Kiritimati'") // 已經是 8 月 15 日 18:00
	a.account("shared-data", "joint", "銀行", 100, "2026-07-01")
	a.account("jia", "private", "銀行", 1, "2026-07-01")
	a.entry("shared-data", "s", "expense", 30, "2026-08-15", "joint")
	get := func(id, ledger string) (int, any) {
		r := request("jia", "GET", "/api/accounts/"+id+"/history", "")
		if ledger != "" {
			r.Header.Set("X-Ledger-Id", ledger)
		}
		return a.send(r)
	}
	status, got := get("joint", "shared")
	if status != http.StatusOK {
		t.Fatalf("檢視者得到 %d %v", status, got)
	}
	same(t, "共用帳本", got, `{"currency":"TWD","points":[{"date":"2026-07-31","balance":100,"balanceTwd":100},{"date":"2026-08-15","balance":70,"balanceTwd":70}]}`)
	if status, _ := get("private", "shared"); status != 404 {
		t.Errorf("在共用帳本看個人帳戶得到 %d", status)
	}
	if status, _ := get("joint", ""); status != 404 {
		t.Errorf("在個人帳本看共用帳戶得到 %d", status)
	}
}

// 已經跨月的時區以帳本為準。建立日期存成時刻時，也用同一個時區。
func TestHistoryTimezone(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	testdb.User(t, s, "u")
	a := testapi.NewAt(t, s, time.Date(2026, 12, 31, 16, 0, 0, 0, time.UTC), Register) // 台北 2027-01-01 00:00
	testdb.Exec(t, s, "INSERT INTO accounts (id, user_id, name, category, initial_balance, currency, created_at) VALUES ('a', 'u', '', 'bank', 1, 'TWD', '')")
	for created, first := range map[string]string{
		"2026-11-30": "2026-11-30", "2026-12-01": "2026-12-31", "1764518400000": "2025-12-31",
		"2026-11-30T15:59:59.000Z": "2026-11-30", "2026-11-30T16:00:00Z": "2026-12-31", "2026-10-31 12:00:00": "2026-10-31", "看不懂": "2027-01-01",
	} {
		testdb.Exec(t, s, "UPDATE accounts SET created_at = $1", created)
		got := testapi.Read[balanceHistory](t, a.Do("u", "GET", "/api/accounts/a/history?months=60", ""), 200)
		if n := len(got.Points); got.Points[0].Date != first || got.Points[n-1].Date != "2027-01-01" {
			t.Errorf("建立日期 %q 從 %s 到 %s，應從 %s 開始", created, got.Points[0].Date, got.Points[n-1].Date, first)
		}
	}
}

// 最後一點和帳戶頁的餘額與約當台幣完全相等，包含沒有匯率的幣別與加起來剛好半分的金額。
func TestHistoryEndsAtBalance(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	testdb.User(t, s, "u")
	a := testapi.New(t, s, Register)
	r := rand.New(rand.NewPCG(1, 2))
	testdb.Exec(t, s, "INSERT INTO exchange_rates (user_id, currency, rate_to_twd) VALUES ('u', 'USD', '31.234'), ('u', 'JPY', '0.2153')")
	currencies := []string{"TWD", "USD", "JPY", "EUR", "KRW"}
	for i := range 10 {
		testdb.Exec(t, s, "INSERT INTO accounts (id, user_id, name, category, initial_balance, currency, created_at) VALUES ($1, 'u', '', 'bank', $2, $3, '2026-01-01')",
			fmt.Sprint(i), float64(r.IntN(1e6))/1000, currencies[i%5])
	}
	for i := range 600 {
		amount := float64(r.IntN(1e6)) / 1000
		testdb.Exec(t, s, "INSERT INTO transactions (id, user_id, type, amount, currency, original_amount, date, account_id) VALUES ($1, 'u', $2, $3, $4, $5, $6, $7)",
			fmt.Sprint(i), []string{"income", "expense", "transfer_in", "transfer_out"}[r.IntN(4)], amount, currencies[r.IntN(5)], amount*float64(r.IntN(2)),
			testapi.Start.AddDate(0, 0, 30-r.IntN(330)).Format(time.DateOnly), fmt.Sprint(r.IntN(10)))
	}
	for _, row := range testapi.Read[[]struct {
		ID, Currency            string
		Balance, TWDAccumulated float64
	}](t, a.Do("u", "GET", "/api/accounts", ""), 200) {
		got := testapi.Read[balanceHistory](t, a.Do("u", "GET", "/api/accounts/"+row.ID+"/history", ""), 200)
		last := got.Points[len(got.Points)-1]
		if last.Balance != row.Balance || got.Currency != row.Currency || len(got.Points) != 12 {
			t.Errorf("%s 最後是 %+v，帳戶頁是 %+v", row.ID, last, row)
		}
		if missing := row.Currency == "KRW"; missing != (last.BalanceTWD == nil) || !missing && *last.BalanceTWD != row.TWDAccumulated {
			t.Errorf("%s（%s）的約當台幣是 %v，帳戶頁是 %v", row.ID, row.Currency, last.BalanceTWD, row.TWDAccumulated)
		}
	}
}
