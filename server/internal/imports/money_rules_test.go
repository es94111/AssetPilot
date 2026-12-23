package imports

import (
	"bytes"
	"encoding/base64"
	"encoding/csv"
	"encoding/json"
	"fmt"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/xuri/excelize/v2"

	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/budgets"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/export"
	"github.com/es94111/AssetPilot/server/internal/golden"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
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
	bad := `{"rows":[{"date":"2026-12-06","type":"支出","amount":320,"twdAmount":321},{"date":"2026-12-06","type":"支出","amount":0.01,"currency":"JPY","fxRate":"0.2"}]}`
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

// 台幣金額存成 0 的舊資料：以前匯出的 Excel 寫 0、CSV 是空白，現在兩種都寫金額。
// 每一種檔案匯入另一個帳本都要成功，金額和匯出前相同，再匯入一次不會重複。
func TestOwnExportCanBeImported(t *testing.T) {
	s := testdb.New(t)
	const stored = `SELECT string_agg(concat_ws(' ', date, trim_scale(amount), trim_scale(original_amount), currency, fx_rate, note), ', ' ORDER BY date) FROM transactions WHERE user_id = $1`
	testdb.User(t, s, "from")
	testdb.Exec(t, s, `INSERT INTO accounts (id, user_id, name) VALUES ('wallet', 'from', '錢包')`)
	testdb.Exec(t, s, `INSERT INTO transactions (id, user_id, type, amount, twd_amount, currency, original_amount, fx_rate, date, account_id, note) VALUES
		('a', 'from', 'expense', 1500, 0, 'TWD', 1500, '1', '2026-12-05', 'wallet', '午餐'), ('b', 'from', 'expense', 100, 0, 'USD', 100, '32', '2026-12-06', 'wallet', ''),
		('c', 'from', 'income', 3200, 0, 'USD', 100, '32', '2026-12-07', '', ''), ('d', 'from', 'income', 640, 640, 'USD', 20, '32', '2026-12-08', '', '')`)
	want := testdb.One[string](t, s, stored, "from")

	files := map[string]string{} // 匯入用的內容
	a := testapi.New(t, s, func(rt *httpapi.Router, d *core.Deps) {
		d.Audit = audit.New(audit.Options{Store: s, Env: d.Env, Now: d.Now, Log: d.Log})
		export.RegisterTransactions(rt, d)
	})
	node := nodeImports(t, s, []nodeRequest{{"from", "transactions/export?format=csv", ""}, {"from", "transactions/export?format=xlsx", ""}})
	for i, format := range []string{"csv", "xlsx"} {
		w := a.Do("from", "GET", "/api/transactions/export?format="+format, "")
		if w.Code != 200 {
			t.Fatal(w.Code, w.Body)
		}
		files[format] = fileRows(t, format, w.Body.Bytes())
		text, _ := node[i].Body["file"].(string)
		b, err := base64.StdEncoding.DecodeString(text)
		if err != nil {
			t.Fatal(err)
		}
		if other := fileRows(t, format, b); other != files[format] {
			t.Errorf("%s 匯出檔兩邊不同\nGo   %s\nNode %s", format, files[format], other)
		}
	}
	if files["csv"] == "" || strings.Contains(files["xlsx"], `"台幣金額":"0"`) || strings.Contains(files["csv"], `"台幣金額":""`) {
		t.Errorf("匯出檔不該再有 0 或空白的台幣金額\n%s\n%s", files["csv"], files["xlsx"])
	}
	// 修正前匯出的 Excel。
	files["old"] = strings.NewReplacer(`"台幣金額":"1500"`, `"台幣金額":0`, `"台幣金額":"100"`, `"台幣金額":0`, `"台幣金額":"3200"`, `"台幣金額":"0"`).Replace(files["xlsx"])
	if strings.Count(files["old"], `"台幣金額":0`)+strings.Count(files["old"], `"台幣金額":"0"`) != 3 {
		t.Fatalf("測試資料不對：%s", files["old"])
	}
	var requests []nodeRequest
	for _, name := range []string{"csv", "xlsx", "old"} {
		testdb.User(t, s, "go-"+name)
		testdb.User(t, s, "node-"+name)
		for range 2 {
			if got := send(t, newDeps(s), "transactions", "go-"+name, files[name]); got.Status != 200 {
				t.Fatalf("%s 匯入失敗：%+v", name, got)
			}
			requests = append(requests, nodeRequest{"node-" + name, "transactions", files[name]})
		}
	}
	nodeImports(t, s, requests)
	for _, name := range []string{"csv", "xlsx", "old"} {
		for _, user := range []string{"go-" + name, "node-" + name} {
			if got := testdb.One[string](t, s, stored, user); got != want {
				t.Errorf("%s 匯入後\n%s\n應為\n%s", user, got, want)
			}
			if n := testdb.One[int](t, s, "SELECT count(*) FROM transactions WHERE user_id = $1 AND twd_amount <> amount", user); n != 0 {
				t.Errorf("%s 有 %d 筆的台幣金額和金額不同", user, n)
			}
		}
	}
}

// fileRows 把匯出檔轉成網頁匯入時送出的內容，每一格都是文字。
func fileRows(t *testing.T, format string, b []byte) string {
	t.Helper()
	var cells [][]string
	var err error
	if format == "csv" {
		cells, err = csv.NewReader(bytes.NewReader(bytes.TrimPrefix(b, []byte("\ufeff")))).ReadAll()
	} else {
		var book *excelize.File
		if book, err = excelize.OpenReader(bytes.NewReader(b)); err == nil {
			cells, err = book.GetRows(book.GetSheetName(0), excelize.Options{RawCellValue: true})
		}
	}
	if err != nil {
		t.Fatal(err)
	}
	var rows []map[string]string
	for _, line := range cells[1:] {
		row := map[string]string{}
		for i, cell := range line {
			row[cells[0][i]] = cell
		}
		if serial, err := strconv.Atoi(row["日期"]); err == nil { // Excel 的日期是序號
			row["日期"] = time.Date(1899, 12, 30+serial, 0, 0, 0, 0, time.UTC).Format(time.DateOnly)
		}
		rows = append(rows, row)
	}
	out, err := json.Marshal(map[string]any{"rows": rows})
	if err != nil {
		t.Fatal(err)
	}
	return string(out)
}
