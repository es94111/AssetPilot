package routes_test

import (
	"archive/zip"
	"bytes"
	"encoding/json"
	"slices"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/reports"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// readEverything 用甲的登入讀遍所有不帶識別碼的 GET，回應不能有乙的名稱。
func (v *isoSite) readEverything(t *testing.T) {
	t.Helper()
	read := 0
	queries := map[string][]string{
		"GET /api/reports":        {"type=expense&from=2026-12-01&to=2026-12-31"},
		"GET /api/reports/export": {"type=expense&from=2026-12-01&to=2026-12-31"},
	}
	for _, op := range isoOperations(t) {
		_, path, _ := strings.Cut(op, " ")
		if !strings.HasPrefix(op, "GET ") || strings.Contains(path, "{") {
			continue
		}
		for _, query := range append(queries[op], "") {
			w := v.send("jia", op, path+"?"+query, "")
			if w.Code == 200 {
				read++
			}
			// 自己放進去的識別碼會原樣回來，只看其他欄位。
			names := slices.DeleteFunc(isoLeaks(w.Body.String(), ""), func(s string) bool {
				return strings.Contains(s, "-id-") || strings.Contains(s, "-broker-") || strings.Contains(s, "-parent-")
			})
			if len(names) > 0 {
				t.Errorf("%s?%s 讓甲看到乙的 %q", op, query, names)
			}
		}
	}
	if read < 50 {
		t.Errorf("只有 %d 個讀取成功，等於沒有測到", read)
	}
}

// addForeignRows 直接在資料庫寫入甲的資料列，全部指向乙的帳戶、分類、標籤與股票。
func (v *isoSite) addForeignRows() {
	v.t.Helper()
	for _, sql := range foreignRows {
		testdb.Exec(v.t, v.s, sql)
	}
}

var foreignRows = []string{
	`INSERT INTO transactions (id, user_id, type, amount, twd_amount, currency, date, created_at, category_id, account_id, transfer_to_account_id, source_recurring_id)
		VALUES ('bad-tx', 'jia', 'expense', 9999, 9999, 'TWD', '2026-12-21', 99, 'categories-id-yi', 'accounts-id-yi', 'accounts-broker-yi', 'recurring-id-yi')`,
	`INSERT INTO categories (id, user_id, name, type, parent_id) VALUES ('bad-category', 'jia', 'x', 'expense', 'categories-parent-yi')`,
	`INSERT INTO transactions (id, user_id, type, amount, twd_amount, currency, date, created_at, category_id, account_id)
		VALUES ('bad-child', 'jia', 'expense', 8888, 8888, 'TWD', '2026-12-21', 98, 'bad-category', 'accounts-id-jia')`,
	`INSERT INTO transaction_tag_links (transaction_id, tag_id, user_id, created_at) VALUES ('bad-tx', 'transaction_tags-id-yi', 'jia', 1)`,
	`INSERT INTO accounts (id, user_id, name, category, linked_bank_id) VALUES ('bad-card', 'jia', 'x', 'credit_card', 'accounts-id-yi')`,
	`INSERT INTO recurring (id, user_id, type, amount, frequency, start_date, category_id, account_id) VALUES ('bad-recurring', 'jia', 'expense', 1, 'monthly', '2026-12-30', 'categories-id-yi', 'accounts-id-yi')`,
	`INSERT INTO budgets (id, user_id, category_id, amount, year_month) VALUES ('bad-budget', 'jia', 'categories-id-yi', 5, '2026-12')`,
	`INSERT INTO stock_transactions (id, user_id, stock_id, type, shares, price, date, account_id) VALUES ('bad-trade', 'jia', 'stocks-id-yi', 'buy', 1, 1, '2026-12-21', 'accounts-broker-yi')`,
	`INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend, account_id) VALUES ('bad-dividend', 'jia', 'stocks-id-yi', '2026-12-21', 1, 'accounts-broker-yi')`,
	`INSERT INTO stock_recurring (id, user_id, stock_id, frequency, start_date, account_id) VALUES ('bad-plan', 'jia', 'stocks-id-yi', 'monthly', '2026-12-31', 'accounts-broker-yi')`,
}

// 資料庫裡可能已經有指向別人的資料列（從 Node 還原過被竄改的備份）。
// 查名稱時要核對擁有者，不能靠寫入時的檢查。
func TestForeignReferencesStayHidden(t *testing.T) {
	t.Parallel()
	v := isoNew(t)
	v.addForeignRows()
	v.readEverything(t)

	// 滿月資訊版、統計信件與對帳不是單純的 GET，直接檢查它們的查詢。
	q, ctx := dbq.New(v.s.Pool), t.Context()
	const from, to = "2026-12-01", "2026-12-31"
	board, err := q.ReportsBoardCategories(ctx, dbq.ReportsBoardCategoriesParams{UserID: "jia", Type: "expense", FromDate: from, ToDate: to})
	if err != nil {
		t.Fatal(err)
	}
	top, err := reports.LoadPeriod(ctx, v.s.Pool, "jia", from, to)
	if err != nil {
		t.Fatal(err)
	}
	var shown []string // 信裡只寫出名稱與顏色
	for _, c := range top.Categories {
		shown = append(shown, c.Name, c.Color)
	}
	recent, err := q.StatsReportRecent(ctx, dbq.StatsReportRecentParams{UserID: "jia", PeriodStart: from, PeriodEnd: to})
	if err != nil {
		t.Fatal(err)
	}
	entries, err := q.ReconciliationLedger(ctx, dbq.ReconciliationLedgerParams{UserID: "jia", DateFrom: from, DateTo: to})
	if err != nil {
		t.Fatal(err)
	}
	for name, rows := range map[string]any{"滿月資訊版": board, "統計信件的分類": shown, "統計信件的近期交易": recent, "對帳": entries} {
		body, err := json.Marshal(rows)
		if err != nil {
			t.Fatal(err)
		}
		if leaks := isoLeaks(string(body), ""); len(leaks) > 0 || !strings.Contains(string(body), "-jia") {
			t.Errorf("%s應該只有甲的名稱，看到乙的 %q：%s", name, leaks, body)
		}
	}
}

type isoRows map[string]any

const isoRestore = "/api/account/data-bundle"

// isoBundle 自製一份完整備份檔，任何登入的人都能上傳。
func isoBundle(t testing.TB, tables map[string]any) []byte {
	t.Helper()
	var out bytes.Buffer
	z := zip.NewWriter(&out)
	add := func(name string, content []byte) {
		f, err := z.Create(name)
		if err == nil {
			_, err = f.Write(content)
		}
		if err != nil {
			t.Fatal(err)
		}
	}
	add("manifest.json", []byte(`{"format":"assetpilot-user-bundle","version":1}`))
	for name, rows := range tables {
		content, raw := rows.([]byte)
		if !raw {
			var err error
			if content, err = json.Marshal(rows); err != nil {
				t.Fatal(err)
			}
		}
		add("data/"+name+".json", content)
	}
	if err := z.Close(); err != nil {
		t.Fatal(err)
	}
	return out.Bytes()
}

// 自製的備份檔不能讓自己的資料指向別人的，別人的資料也不能改變。
func TestBundleCannotReferenceOthers(t *testing.T) {
	t.Parallel()
	v := isoNew(t)
	before := isoVictim(t, v.s)
	w := v.Do("jia", "POST", isoRestore, isoBundle(t, map[string]any{
		"transactions": []isoRows{{"id": "r47-tx", "type": "expense", "amount": 1, "twd_amount": 1, "currency": "TWD", "date": "2026-12-21", "created_at": 1,
			"exclude_from_stats": 0, "is_fx_fee": 0, "category_id": "categories-id-yi", "account_id": "accounts-id-yi", "transfer_to_account_id": "accounts-broker-yi"}},
		"stock_transactions": []isoRows{{"id": "r47-trade", "stock_id": "stocks-id-yi", "type": "buy", "shares": 1, "price": 1, "date": "2026-12-21"}},
		"stock_dividends":    []isoRows{{"id": "r47-dividend", "stock_id": "stocks-id-yi", "date": "2026-12-21", "cash_dividend": 1}},
		"stock_recurring":    []isoRows{{"id": "r47-plan", "stock_id": "stocks-id-yi", "frequency": "monthly", "start_date": "2026-12-31"}},
	}))
	var got struct {
		PerTable map[string]map[string]int `json:"perTable"`
	}
	if err := json.Unmarshal(w.Body.Bytes(), &got); err != nil || w.Code != 200 {
		t.Fatalf("還原沒有成功：%d %s", w.Code, w.Body)
	}
	if got.PerTable["transactions"]["inserted"] != 1 || got.PerTable["stock_transactions"]["skipped"] != 1 || got.PerTable["stock_dividends"]["skipped"] != 1 || got.PerTable["stock_recurring"]["skipped"] != 1 {
		t.Errorf("交易要留下、股票的三列要略過：%v", got.PerTable)
	}
	v.crossReferences("還原")
	v.readEverything(t)
	if gone, added := isoDiff(before, isoVictim(t, v.s)); len(gone)+len(added) > 0 {
		t.Errorf("乙的資料改變：%q %q", gone, added)
	}
}

// transaction_id 有唯一限制。自己的發票綁到別人的交易之後，別人就不能替那筆交易綁定發票。
// 欄位名稱寫成大寫時，資料庫會當成同一個欄位，檢查不能因此漏掉。
func TestBundleCannotTakeOtherTransaction(t *testing.T) {
	t.Parallel()
	for _, name := range []string{"transaction_id", "TRANSACTION_ID"} {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			v := isoNew(t)
			w := v.Do("jia", "POST", isoRestore, isoBundle(t, map[string]any{"expense_invoices": []isoRows{{
				"id": "r47-invoice", "invoice_number": "AB12345678", "issue_date": "2026-12-01", "issued_at": "2026-12-01", "period": "11512", "seller_name": "s",
				"seller_id": "1", "invoice_total": 1, "allocation_method": "proportional", name: "transactions-free-yi",
			}}}))
			if w.Code != 200 {
				t.Fatalf("還原沒有成功：%d %s", w.Code, w.Body)
			}
			if n := testdb.One[int](t, v.s, "SELECT count(*) FROM expense_invoices WHERE id = 'r47-invoice' AND transaction_id IS NULL"); n != 1 {
				t.Error("甲的發票要還原，但不能綁到乙的交易")
			}
			w = v.Do("yi", "PATCH", "/api/invoices/expense_invoices-id-yi", []byte(`{"transactionId":"transactions-free-yi"}`))
			if w.Code != 200 {
				t.Errorf("乙不能替自己的交易綁定發票：%d %s", w.Code, w.Body)
			}
		})
	}
}
