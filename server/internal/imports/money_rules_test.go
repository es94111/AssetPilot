package imports

import (
	"encoding/json"
	"fmt"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/budgets"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/golden"
	"github.com/es94111/AssetPilot/server/internal/reports"
	"github.com/es94111/AssetPilot/server/internal/tags"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func TestTWDAmountMatchesNode(t *testing.T) {
	for i, c := range golden.Load[struct {
		Amount, OriginalAmount, FXRate, Out float64
		Currency                            string
	}](t, "import-twd") {
		if got := twdAmount(c.Amount, c.OriginalAmount, c.Currency, c.FXRate); got != c.Out {
			t.Errorf("第 %d 筆 %+v 得到 %v", i, c, got)
		}
	}
}

// 「台幣金額」是選填欄位。匯入檔沒有這一欄時，預算、標籤統計與報表要看到相同的支出。
// 修正前匯入、已經存成 0 的舊資料也要算進去。
func TestImportWithoutTWDColumn(t *testing.T) {
	s := testdb.New(t)
	users := []string{"go", "node", "old"}
	for _, user := range users {
		testdb.User(t, s, user)
		testdb.Exec(t, s, `INSERT INTO budgets (id, user_id, category_id, year_month, amount, created_at, updated_at) VALUES ($1, $2, NULL, '2026-12', 1000, 1, 1)`, "b-"+user, user)
	}
	const body = `{"autoCreate":true,"rows":[{"日期":"2026-12-05","類型":"支出","分類":"聚餐","金額":"1500","帳戶":"錢包","標籤":"旅遊"}]}`
	for _, user := range []string{"go", "old"} {
		if got := send(t, newDeps(s), "transactions", user, body); got.Status != 200 {
			t.Fatalf("匯入失敗：%+v", got)
		}
	}
	testdb.Exec(t, s, "UPDATE transactions SET twd_amount = 0 WHERE user_id = 'old'")
	if got := nodeImports(t, s, []nodeRequest{{"node", "transactions", body}}); got[0].Status != 200 {
		t.Fatalf("Node 匯入失敗：%+v", got)
	}
	a := testapi.New(t, s, budgets.Register, tags.Register, reports.Register)
	for _, user := range users {
		report := testapi.Read[struct{ Total float64 }](t, a.Do(user, "GET", "/api/reports?type=expense&from=2026-12-01&to=2026-12-31", ""), 200)
		var rows []struct {
			Used float64 `json:"used"`
		}
		list := testapi.Read[json.RawMessage](t, a.Do(user, "GET", "/api/budgets?yearMonth=2026-12", ""), 200)
		if err := json.Unmarshal(list, &rows); err != nil || len(rows) != 1 {
			t.Fatalf("預算：%s（%v）", list, err)
		}
		stats := testapi.Read[struct{ Combined struct{ Expense float64 } }](t, a.Do(user, "GET", "/api/tags/stats", ""), 200)
		if report.Total != 1500 || rows[0].Used != 1500 || stats.Combined.Expense != 1500 {
			t.Errorf("%s 的報表、預算、標籤統計是 %v、%v、%v，都應為 1500", user, report.Total, rows[0].Used, stats.Combined.Expense)
		}
	}
}

// 外幣交易：只寫原幣金額時乘上匯率，已經分開寫台幣與原幣時照檔案的金額。重複匯入與修正前匯入的資料都不能再寫一次。
func TestImportForeignAmounts(t *testing.T) {
	s := testdb.New(t)
	const stored = `SELECT string_agg(concat_ws(' ', date, trim_scale(amount), trim_scale(twd_amount), currency, trim_scale(original_amount)), ', ' ORDER BY date) FROM transactions WHERE user_id = $1`
	rows := `{"date":"2026-12-01","type":"支出","amount":100,"currency":"USD","fxRate":"32"},
		{"date":"2026-12-02","type":"支出","amount":3200,"currency":"USD","originalAmount":100,"fxRate":"32"},
		{"date":"2026-12-03","type":"支出","amount":100,"currency":"USD"},
		{"date":"2026-12-04","type":"支出","amount":12.5,"currency":"TWD","fxRate":"32"},
		{"date":"2026-12-05","type":"支出","amount":320,"currency":"USD","originalAmount":10,"fxRate":"32","twdAmount":320}`
	const want = "2026-12-01 3200 3200 USD 100, 2026-12-02 3200 3200 USD 100, 2026-12-03 100 100 USD 100, 2026-12-04 12.5 12.5 TWD 12.5, 2026-12-05 320 320 USD 10"
	bad := `{"rows":[{"date":"2026-12-06","type":"支出","amount":320,"twdAmount":0},{"date":"2026-12-06","type":"支出","amount":0.01,"currency":"JPY","fxRate":"0.2"}]}`
	var requests []nodeRequest
	for _, body := range []string{`{"rows":[` + rows + `]}`, `{"rows":[` + rows + `]}`, bad} {
		requests = append(requests, nodeRequest{"node", "transactions", body})
	}
	for _, user := range []string{"go", "node"} {
		testdb.User(t, s, user)
		// 修正前匯入的同一筆外幣交易，amount 是原幣金額。
		testdb.Exec(t, s, `INSERT INTO transactions (id, user_id, type, amount, twd_amount, currency, original_amount, fx_rate, date, category_id, account_id, note)
			VALUES ($1, $2, 'expense', 50, 0, 'USD', 50, '32', '2026-11-30', '', '', '')`, "old-"+user, user)
	}
	old := `{"rows":[{"date":"2026-11-30","type":"支出","amount":50,"currency":"USD","fxRate":"32"}]}`
	requests = append(requests, nodeRequest{"node", "transactions", old})
	node := nodeImports(t, s, requests)
	d := newDeps(s)
	for i, counts := range []string{"5 0", "0 5", "0 2", "0 1"} {
		got := send(t, d, "transactions", "go", requests[i].Body)
		if fmt.Sprint(got) != fmt.Sprint(node[i]) {
			t.Errorf("第 %d 次匯入兩邊不同\nGo   %v\nNode %v", i+1, got, node[i])
		}
		b, _ := json.Marshal(got.Body)
		var result struct {
			Imported int `json:"imported"`
			Skipped  int `json:"skipped"`
		}
		if err := json.Unmarshal(b, &result); err != nil || fmt.Sprint(result.Imported, result.Skipped) != counts {
			t.Errorf("第 %d 次匯入得到 %s，應為新增與略過 %s", i+1, b, counts)
		}
	}
	for _, user := range []string{"go", "node"} {
		if got := testdb.One[string](t, s, stored, user); got != "2026-11-30 50 0 USD 50, "+want {
			t.Errorf("%s 存成\n%s\n應為\n%s", user, got, want)
		}
	}
}

// 儲蓄目標、預算推播與 MCP 也要把存成 0 的舊資料當成沒有填，改用 amount。
func TestOldZeroTWDIsCountedElsewhere(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "u")
	testdb.Exec(t, s, `INSERT INTO categories (id, user_id, name, type) VALUES ('c', 'u', '聚餐', 'expense')`)
	testdb.Exec(t, s, `INSERT INTO budgets (id, user_id, category_id, year_month, amount, created_at, updated_at) VALUES ('b', 'u', 'c', '2026-12', 1600, 1, 1)`)
	testdb.Exec(t, s, `INSERT INTO transactions (id, user_id, type, amount, twd_amount, category_id, date) VALUES ('old', 'u', 'expense', 1500, 0, 'c', '2026-12-05'), ('new', 'u', 'expense', 200, 200, 'c', '2026-12-06')`)
	q, ctx := dbq.New(s.Pool), t.Context()
	spent, err := q.AccountsGoalCategorySpent(ctx, dbq.AccountsGoalCategorySpentParams{CategoryID: "c", UserID: "u", StartDate: "2026-12-01", Today: "2026-12-31"})
	if err != nil || spent != 1700 {
		t.Errorf("儲蓄目標算到 %v（%v），應為 1700", spent, err)
	}
	month := "2026-12"
	if exceeded, err := q.PushExceededBudgets(ctx, dbq.PushExceededBudgetsParams{UserID: "u", YearMonth: &month}); err != nil || len(exceeded) != 1 {
		t.Errorf("花了 1700 元、預算 1600 元，應推播一筆，得到 %v（%v）", exceeded, err)
	}
	if list, err := q.MCPBudgets(ctx, dbq.MCPBudgetsParams{UserID: "u", YearMonth: month, PageSize: 10}); err != nil || len(list) != 1 || list[0].Used != 1700 {
		t.Errorf("MCP 預算得到 %+v（%v），應為 1700", list, err)
	}
}
