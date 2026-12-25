package main

import (
	"fmt"
	"reflect"
	"slices"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// v8.1.0 發布前審查找到的問題，每個測試對應一項。

func toolByName(t *testing.T, name string) operation {
	t.Helper()
	ops, err := parseCatalog(catalog)
	if err != nil {
		t.Fatal(err)
	}
	for _, op := range ops {
		if op.Name == name {
			return op
		}
	}
	t.Fatalf("沒有工具 %s", name)
	return operation{}
}

// 只改一個欄位時，schema 沒有標成必填、說明也沒有提到的欄位，不能被清空或換成別的意思。
func TestReviewPartialUpdateIsNotSilentlyDestructive(t *testing.T) {
	r := newRig(t)
	c := r.basics()
	r.investments(c)
	r.login(allScopes())
	r.write("ledgerUpdateExchangeRatesCurrency", obj{"currency": "USD", "body": obj{"rateToTwd": 32}})

	// changed 列出沒有要求修改卻變了的欄位。
	changed := func(name string, before, after obj, sent obj) {
		t.Helper()
		var lost []string
		for k, v := range before {
			if _, asked := sent[k]; asked || slices.Contains([]string{"updatedAt", "updated_at", "used", "createdAt"}, k) {
				continue
			}
			if !reflect.DeepEqual(v, after[k]) {
				lost = append(lost, fmt.Sprintf("%s：%v → %v", k, v, after[k]))
			}
		}
		slices.Sort(lost)
		if len(lost) > 0 {
			t.Errorf("%s 只送 %v，伺服器回 200，卻改掉 %s\n工具說明：%s", name, sent, strings.Join(lost, "；"), toolByName(t, name).Description)
		} else {
			t.Logf("%s 只送 %v，其他欄位不變", name, sent)
		}
	}
	update := func(name, id string, body obj, read func() obj) {
		t.Helper()
		before := read()
		_, _, ok := r.try(name, confirmed(obj{toolID(t, name): id, "body": body}))
		if !ok {
			t.Logf("%s 只送 %v 被拒絕：%d %s", name, body, r.last.status, r.last.reply)
			return
		}
		changed(name, before, read(), body)
	}
	one := func(tool, key, id string) func() obj {
		return func() obj { m, _ := r.must(tool, obj{key: id}).(obj); return m }
	}
	listed := func(tool, id string) func() obj {
		return func() obj { return find(r.must(tool, nil), "id", id) }
	}

	budget := r.id(r.write("ledgerCreateBudget", obj{"body": obj{"amount": 3000, "yearMonth": "2026-12", "categoryId": c.food}}), "id")
	update("ledgerUpdateBudgetsId", budget, obj{"amount": 3500}, one("ledgerGetBudgetsId", "id", budget))
	update("ledgerUpdateBudgetsId", budget, obj{"amount": 3500, "yearMonth": "2026-12"}, one("ledgerGetBudgetsId", "id", budget))

	tx := r.id(r.write("ledgerCreateTransaction", obj{"body": obj{"type": "expense", "amount": 10, "currency": "USD", "fxRate": 30, "date": "2026-12-10", "categoryId": c.lunch, "accountId": c.usdAc, "note": "飯店", "excludeFromStats": true}}), "id")
	update("ledgerUpdateTransaction", tx, obj{"note": "只改備註"}, one("ledgerGetTransactionsTxid", "txId", tx))
	update("ledgerUpdateTransaction", tx, obj{"type": "expense", "amount": 12, "date": "2026-12-10"}, one("ledgerGetTransactionsTxid", "txId", tx))

	rec := r.id(r.write("ledgerCreateRecurring", obj{"body": obj{"type": "expense", "amount": 10, "currency": "USD", "fxRate": 30, "categoryId": c.lunch, "accountId": c.bank, "frequency": "monthly", "startDate": "2027-01-05", "note": "雲端空間"}}), "id")
	update("ledgerUpdateRecurring", rec, obj{"amount": 12}, listed("ledgerGetRecurring", rec))
	update("ledgerUpdateRecurring", rec, obj{"amount": 12, "categoryId": c.lunch, "accountId": c.bank, "frequency": "monthly", "startDate": "2027-01-05"}, listed("ledgerGetRecurring", rec))

	goal := r.id(r.write("ledgerCreateSavingsGoal", obj{"body": obj{"name": "旅費", "targetAmount": 500000, "targetDate": "2027-12-31", "accountId": c.bank}}), "id")
	update("ledgerUpdateSavingsGoal", goal, obj{"name": "旅費", "targetAmount": 600000, "targetDate": "2027-12-31"}, one("ledgerGetSavingsGoal", "id", goal))

	plan := r.id(r.write("ledgerCreateRepaymentPlan", obj{"body": obj{"name": "車貸", "principal": 120000, "annualRatePercent": 2.5, "periods": 12, "startDate": "2026-12-01", "accountId": c.bank}}), "id")
	update("ledgerUpdateRepaymentPlan", plan, obj{"name": "車貸二", "principal": 120000, "periods": 12, "startDate": "2026-12-01"}, func() obj {
		m := one("ledgerGetRepaymentPlan", "id", plan)()
		delete(m, "schedule")
		return m
	})

	stockPlan := r.id(r.write("ledgerCreateStockRecurring", obj{"body": obj{"stockId": c.tw, "amount": 3000, "frequency": "monthly", "startDate": "2027-01-05", "accountId": c.broker, "note": "長期"}}), "id")
	update("ledgerUpdateStockRecurring", stockPlan, obj{"stockId": c.tw, "amount": 4000, "frequency": "monthly", "startDate": "2027-01-05"}, listed("ledgerGetStockRecurring", stockPlan))

	trade := r.id(r.write("ledgerCreateStockTransaction", obj{"body": obj{"stockId": c.tw, "date": "2026-12-21", "type": "buy", "shares": 100, "price": 900, "accountId": c.broker, "note": "加碼"}}), "id")
	update("ledgerUpdateStockTransaction", trade, obj{"date": "2026-12-21", "type": "buy", "shares": 100, "price": 905}, listed("ledgerGetStockTransactions", trade))

	dividend := r.id(r.write("ledgerCreateStockDividend", obj{"body": obj{"stockId": c.tw, "date": "2026-12-22", "cashDividend": 500, "accountId": c.broker, "note": "年配"}}), "id")
	update("ledgerUpdateStockDividend", dividend, obj{"date": "2026-12-22", "cashDividend": 600}, listed("ledgerGetStockDividends", dividend))
	update("ledgerUpdateStockDividend", dividend, obj{"date": "2026-12-22", "cashDividend": 600, "accountId": c.broker}, listed("ledgerGetStockDividends", dividend))
}

// 照工具說明的做法修改：先查詢，每個必填欄位都送回查到的值，只換掉想改的那一個。其他欄位都要和原本一樣。
func TestReviewWholeUpdateKeepsTheRest(t *testing.T) {
	r := newRig(t)
	c := r.basics()
	r.login(allScopes())
	r.write("ledgerUpdateExchangeRatesCurrency", obj{"currency": "USD", "body": obj{"rateToTwd": 32}}) // 和下面交易自己的匯率不同
	snake := func(key string) string {
		var out strings.Builder
		for _, ch := range key {
			if ch >= 'A' && ch <= 'Z' {
				out.WriteByte('_')
				ch += 'a' - 'A'
			}
			out.WriteRune(ch)
		}
		return out.String()
	}
	update := func(name, id string, change obj, read func() obj) {
		t.Helper()
		before, body := read(), obj{}
		for _, key := range toolByName(t, name).InputSchema.Properties["body"].Required {
			v, ok := before[key]
			if !ok {
				v, ok = before[snake(key)]
			}
			if !ok {
				t.Fatalf("%s 要求 %s，查詢的回應卻沒有：%v", name, key, before)
			}
			body[key] = v
		}
		if name == "ledgerUpdateRecurring" { // 說明寫了 amount 要用查到的 originalAmount
			body["amount"] = before["originalAmount"]
		}
		if before["tax_auto_calculated"] == 1.0 {
			body["tax"] = nil
		}
		for k, v := range change {
			body[k] = v
		}
		r.write(name, obj{toolID(t, name): id, "body": body})
		after := read()
		for k, v := range change {
			if got, ok := after[k]; ok && !reflect.DeepEqual(got, v) {
				t.Errorf("%s 沒有改到 %s：%v", name, k, got)
			}
		}
		for k, v := range before {
			_, asked := change[k]
			same := reflect.DeepEqual(v, after[k]) || v == "" && after[k] == nil // 沒有分類有兩種寫法
			if !asked && !slices.Contains([]string{"updatedAt", "updated_at"}, k) && !same {
				t.Errorf("%s 只想改 %v，%s 卻從 %v 變成 %v", name, change, k, v, after[k])
			}
		}
	}
	one := func(tool, key, id string) func() obj {
		return func() obj { m, _ := r.must(tool, obj{key: id}).(obj); delete(m, "schedule"); return m }
	}
	listed := func(tool, id string) func() obj {
		return func() obj { return find(r.must(tool, nil), "id", id) }
	}
	add := func(name string, body obj) string { return r.id(r.write(name, obj{"body": body}), "id") }

	usd := obj{"type": "expense", "amount": 10, "currency": "USD", "fxRate": 30, "date": "2026-12-10", "categoryId": c.lunch, "accountId": c.card, "note": "飯店", "excludeFromStats": true, "tagIds": []string{c.tag}, "fxFee": 7}
	tx := add("ledgerCreateTransaction", usd)
	update("ledgerUpdateTransaction", tx, obj{"note": "只改備註"}, one("ledgerGetTransactionsTxid", "txId", tx))
	update("updateV1Transaction", tx, obj{"date": "2026-12-11"}, one("ledgerGetTransactionsTxid", "txId", tx))
	transfer := r.id(r.write("ledgerCreateTransfer", obj{"body": obj{"fromAccountId": c.bank, "toAccountId": c.bank2, "amount": 100, "date": "2026-12-14"}}), "transferOut", "id")
	update("ledgerUpdateTransaction", transfer, obj{"note": "搬家"}, one("ledgerGetTransactionsTxid", "txId", transfer))

	budget := add("ledgerCreateBudget", obj{"amount": 3000, "yearMonth": "2026-12", "categoryId": c.food})
	update("ledgerUpdateBudgetsId", budget, obj{"amount": 3500.0}, one("ledgerGetBudgetsId", "id", budget))
	rec := add("ledgerCreateRecurring", obj{"type": "expense", "amount": 10, "currency": "USD", "fxRate": 30, "fxFee": 9, "excludeFromStats": true, "categoryId": c.lunch, "accountId": c.card, "frequency": "monthly", "startDate": "2027-01-05", "note": "雲端空間"})
	update("ledgerUpdateRecurring", rec, obj{"note": "雲端硬碟"}, listed("ledgerGetRecurring", rec))
	goal := add("ledgerCreateSavingsGoal", obj{"name": "旅費", "targetAmount": 500000, "targetDate": "2027-12-31", "accountId": c.bank})
	update("ledgerUpdateSavingsGoal", goal, obj{"name": "去日本"}, one("ledgerGetSavingsGoal", "id", goal))
	plan := add("ledgerCreateRepaymentPlan", obj{"name": "車貸", "principal": 120000, "annualRatePercent": 2.5, "periods": 12, "startDate": "2026-12-01", "accountId": c.bank})
	update("ledgerUpdateRepaymentPlan", plan, obj{"name": "機車貸款"}, one("ledgerGetRepaymentPlan", "id", plan))

	stock := add("ledgerCreateStock", obj{"symbol": "2330", "name": "台積電"})
	stockPlan := add("ledgerCreateStockRecurring", obj{"stockId": stock, "amount": 3000, "frequency": "monthly", "startDate": "2027-01-05", "accountId": c.broker, "note": "長期"})
	update("ledgerUpdateStockRecurring", stockPlan, obj{"note": "退休"}, listed("ledgerGetStockRecurring", stockPlan))
	buy := add("ledgerCreateStockTransaction", obj{"stockId": stock, "date": "2026-12-01", "type": "buy", "shares": 1000, "price": 900, "fee": 33, "accountId": c.broker, "note": "加碼"})
	update("ledgerUpdateStockTransaction", buy, obj{"note": "第一次買"}, listed("ledgerGetStockTransactions", buy))
	sell := add("ledgerCreateStockTransaction", obj{"stockId": stock, "date": "2026-12-02", "type": "sell", "shares": 500, "price": 950, "accountId": c.broker, "note": "獲利"})
	update("ledgerUpdateStockTransaction", sell, obj{"note": "停利"}, listed("ledgerGetStockTransactions", sell))
	dividend := add("ledgerCreateStockDividend", obj{"stockId": stock, "date": "2026-12-22", "cashDividend": 500, "accountId": c.broker, "note": "年配"})
	update("ledgerUpdateStockDividend", dividend, obj{"note": "季配"}, listed("ledgerGetStockDividends", dividend))
}

// 伺服器自己也要擋，直接用 API 的程式才不會清掉資料。
func TestReviewServerRefusesPartialUpdates(t *testing.T) {
	r := newRig(t)
	c := r.basics()
	budget := r.id(r.write("ledgerCreateBudget", obj{"body": obj{"amount": 3000, "yearMonth": "2026-12", "categoryId": c.food}}), "id")
	for body, reason := range map[string]string{"": "JSON 物件", `{"amount":3500}`: "yearMonth、categoryId", `{"amount":3500,"yearMonth":"2026-12"}`: "缺少 categoryId"} {
		status, reply := r.http("PUT", "/api/v1/ledger/budgets/"+budget, body)
		if status != 400 || !strings.Contains(reply, reason) || !strings.Contains(reply, "ValidationError") {
			t.Errorf("%q 得到 %d %s", body, status, reply)
		}
	}
	if got := r.must("ledgerGetBudgetsId", obj{"id": budget}); at(got, "categoryId") != c.food || at(got, "amount") != 3000.0 {
		t.Errorf("被拒絕的修改動到了預算：%v", got)
	}
	if status, reply := r.http("PUT", "/api/v1/ledger/budgets/"+budget, `{"amount":3500,"yearMonth":"2026-12","categoryId":null}`); status != 200 {
		t.Errorf("明確送出 null 得到 %d %s", status, reply)
	}
}

func toolID(t *testing.T, name string) string {
	path := toolByName(t, name).Path
	return strings.Trim(path[strings.LastIndex(path, "{"):], "{}")
}

// 照 schema 只填必填欄位，伺服器卻回 400，代表必填標示有漏。
func TestReviewRequiredFieldsAreMarked(t *testing.T) {
	r := newRig(t)
	c := r.basics()
	budget := r.id(r.write("ledgerCreateBudget", obj{"body": obj{"amount": 3000, "yearMonth": "2026-12"}}), "id")
	for _, tc := range []struct {
		name string
		args obj
	}{
		{"ledgerUpdateBudgetsId", obj{"id": budget, "body": obj{}}},
		{"ledgerCreateAccountsImport", obj{"body": obj{}}},
		{"ledgerCreateCategoriesImport", obj{"body": obj{}}},
		{"ledgerCreateCategoriesReorder", obj{"body": obj{}}},
		{"ledgerCreateCategoriesReorder", obj{"body": obj{"scope": "expense", "items": []obj{{"id": c.food}}}}},
		{"ledgerCreateReconciliationImport", obj{"body": obj{}}},
		{"ledgerCreateReconciliationImport", obj{"body": obj{"accountId": c.bank, "content": "日期,金額\n2026-12-10,-1\n"}}},
		{"ledgerCreateReconciliationProfiles", obj{"body": obj{}}},
		{"ledgerCreateReconciliationProfiles", obj{"body": obj{"name": "銀行", "profile": obj{"date": "日期", "amount": "金額"}}}},
		{"ledgerDeleteReconciliationProfiles", obj{}},
	} {
		_, text, ok := r.try(tc.name, confirmed(tc.args))
		if ok || r.last.status != 0 || !strings.Contains(text, "不符合規格") {
			t.Errorf("%s %v 應該在送出以前就說明哪裡不對，伺服器回 %d %s，AI 看到「%s」", tc.name, tc.args, r.last.status, clip(r.last.reply), text)
		}
	}
	// 送出英文類型或猜錯欄位名稱時，伺服器會回 200 但一筆都沒有進去，所以要在送出以前擋下。
	row := obj{"date": "2026-12-01", "type": "expense", "amount": 5, "category": "中餐", "account": "銀行"}
	if _, text, ok := r.try("ledgerImportTransactions", confirmed(obj{"body": obj{"rows": []obj{row}}})); ok || !strings.Contains(text, "支出") {
		t.Errorf("類型填英文時要列出可以用的值：%s", text)
	}
	row["type"] = "支出"
	if got := r.write("ledgerImportTransactions", obj{"body": obj{"rows": []obj{row}}}); at(got, "imported") != 1.0 {
		t.Errorf("匯入交易得到 %v", got)
	}
	if _, text, ok := r.try("ledgerCreateAccountsImport", confirmed(obj{"body": obj{"rows": []obj{{"accountName": "台幣活存", "balance": 1000}}}})); ok || !strings.Contains(text, "name") {
		t.Errorf("帳戶的欄位名稱寫錯時要說明缺少 name：%s", text)
	}
}

// 工具說明要提到會連帶刪除或清空的資料，寫入前的確認才有意義。這些警告在 OpenAPI 有寫。
func TestReviewWarningsReachTheTool(t *testing.T) {
	for name, warning := range map[string]string{
		"ledgerDeleteStock":            "一併刪除",
		"ledgerUpdateStockRecurring":   "清空",
		"ledgerUpdateStockDividend":    "清空",
		"updateV1Transaction":          "清除原值",
		"ledgerSetExchangeRates":       "會被刪除",
		"ledgerToggleStockRecurring":   "每次呼叫",
		"ledgerProcessStockRecurring":  "中途斷線",
		"ledgerCreateStocksBatchFetch": "只查價",
	} {
		if d := toolByName(t, name).Description; !strings.Contains(d, warning) {
			t.Errorf("%s 的說明沒有「%s」：%s", name, warning, d)
		}
	}
}

// AI 要看得到被拒絕的原因，才能自己改正或告訴使用者。
func TestReviewRefusalReasonReachesTheTool(t *testing.T) {
	r := newRig(t)
	c := r.basics()
	r.write("ledgerCreateTransaction", obj{"body": obj{"type": "expense", "amount": 5, "date": "2026-12-10", "categoryId": c.lunch, "accountId": c.bank}})
	for _, tc := range []struct {
		name   string
		args   obj
		reason string
	}{
		{"ledgerCreateTransaction", obj{"body": obj{"type": "expense", "amount": 5, "date": "2026-12-10", "categoryId": c.food, "accountId": c.bank}}, "子分類"},
		{"deleteV1Account", obj{"id": c.bank}, "AccountInUse"},
		{"ledgerCreateTransfer", obj{"body": obj{"fromAccountId": c.bank, "toAccountId": c.usdAc, "amount": 5, "date": "2026-12-10"}}, "CrossCurrencyTransfer"},
		{"ledgerCreditCardRepayment", obj{"body": obj{"fromAccountId": c.bank, "totalAmount": 100}}, "NoPayableCards"},
	} {
		_, text, ok := r.try(tc.name, confirmed(tc.args))
		if ok {
			t.Errorf("%s 應該被拒絕", tc.name)
			continue
		}
		if !strings.Contains(text, tc.reason) || strings.Contains(text, "避免重複寫入") {
			t.Errorf("%s 伺服器說 %d %s\nAI 只看到「%s」", tc.name, r.last.status, clip(r.last.reply), text)
		}
	}
}

// 權限不同的權杖只能看到自己有權限的內容。
func TestReviewResponsesStayInsideScopes(t *testing.T) {
	r := newRig(t)
	c := r.basics()
	r.write("ledgerCreateTransaction", obj{"body": obj{"type": "expense", "amount": 4321, "date": "2026-12-10", "categoryId": c.lunch, "accountId": c.bank}})
	r.write("ledgerCreateSavingsGoal", obj{"body": obj{"name": "祕密目標", "targetAmount": 98765, "targetDate": "2026-12-30", "accountId": c.bank}})
	r.write("ledgerCreateRepaymentPlan", obj{"body": obj{"name": "車貸", "principal": 120000, "periods": 12, "startDate": "2026-12-01", "accountId": c.bank}})
	r.write("ledgerCreateBudget", obj{"body": obj{"amount": 65432, "yearMonth": "2026-12"}})
	testdb.Exec(t, r.s, "UPDATE savings_goals SET start_date = '2026-01-01', target_date = '2026-12-25', target_amount = 987654")
	send := func(scopes, method, path, body string) string {
		t.Helper()
		r.login(scopes)
		status, reply := r.http(method, path, body)
		t.Logf("%s｜%s %s → %d %s", scopes, method, path, status, clip(reply))
		return reply
	}
	// 沒有 accounts:read 時 GET /goals 是 403，POST 與 PUT 卻在回應裡給出帳戶餘額。
	if reply := send("planning:read planning:write", "GET", "/api/v1/ledger/goals", ""); !strings.Contains(reply, "accounts:read") {
		t.Errorf("GET goals 應該要求 accounts:read：%s", reply)
	}
	if reply := send("planning:read planning:write", "POST", "/api/v1/ledger/goals", `{"name":"x","targetAmount":1000000,"targetDate":"2027-12-31","accountId":"`+c.bank+`"}`); strings.Contains(reply, "95679") {
		t.Errorf("只有 planning 權限，新增目標就讀到帳戶餘額 95679")
	}
	if reply := send("planning:read", "GET", "/api/v1/ledger/budgets", ""); strings.Contains(reply, `"used":4321`) {
		t.Errorf("只有 planning:read 就讀到這個月的支出合計（v1 的 /budgets 要 transactions:read）")
	}
	const reports = "reports:read accounts:read transactions:read investments:read invoices:read"
	if reply := send(reports, "GET", "/api/v1/ledger/dashboard", ""); strings.Contains(reply, "祕密目標") {
		t.Errorf("沒有 planning:read，儀表板帶出儲蓄目標的名稱與金額")
	}
	if reply := send(reports, "GET", "/api/v1/ledger/home", ""); strings.Contains(reply, "65432") {
		t.Errorf("沒有 planning:read，首頁帶出預算金額")
	}
}

// 讀取的工具不能改到資料，也不能替使用者補記固定收支。對外連線列出來供人核對。
func TestReviewReadsDoNotWrite(t *testing.T) {
	r := newRig(t)
	c := r.basics()
	r.investments(c)
	r.login(allScopes())
	r.write("ledgerCreateRecurring", obj{"body": obj{"type": "expense", "amount": 500, "categoryId": c.lunch, "accountId": c.bank, "frequency": "daily", "startDate": "2026-12-01"}})
	r.write("ledgerCreateStockRecurring", obj{"body": obj{"stockId": c.tw, "amount": 3000, "frequency": "monthly", "startDate": "2026-12-01", "accountId": c.broker}})
	r.write("ledgerUpdateExchangeRatesCurrency", obj{"currency": "USD", "body": obj{"rateToTwd": 32}})
	r.write("ledgerUpdateExchangeRateSettings", obj{"body": obj{"autoUpdate": true}})
	tx := r.id(r.write("ledgerCreateTransaction", obj{"body": obj{"type": "expense", "amount": 5, "date": "2026-12-10", "categoryId": c.lunch, "accountId": c.card}}), "id")
	ids := map[string]string{"accounts": c.card, "categories": c.lunch, "transactions": tx, "stocks": c.tw, "exchange-rates": "USD"}
	ops, _ := parseCatalog(catalog)
	before := r.snapshot()
	r.out.take()
	for _, op := range ops {
		if op.Method != "GET" {
			continue
		}
		args := obj{}
		for key := range op.InputSchema.Properties {
			switch key {
			case "ledgerId", "query":
			default:
				parts := strings.Split(strings.TrimPrefix(strings.TrimPrefix(op.Path, "/api/v1/"), "ledger/"), "/")
				if args[key] = ids[parts[0]]; args[key] == "" {
					args[key] = "missing"
				}
			}
		}
		if op.Name == "ledgerGetStocksQuote" {
			args["query"] = obj{"symbol": "2330"}
		}
		if op.Name == "ledgerGetReports" {
			args["query"] = obj{"include": "infoBoard", "baseCurrency": "USD"}
		}
		_, _, ok := r.try(op.Name, args)
		if calls := r.out.take(); len(calls) > 0 {
			t.Logf("%s 對外連線 %d 次，例如 %s", op.Name, len(calls), calls[0])
		}
		if !ok && args["id"] != "missing" && args["sessionId"] != "missing" {
			t.Logf("%s 得到 %d %s", op.Name, r.last.status, clip(r.last.reply))
		}
		after := r.snapshot()
		for table, was := range before {
			// 資訊看板會補上全站共用的月收盤價，不是這本帳本的資料。
			shared := op.Name == "ledgerGetReports" && table == "stock_month_close_prices"
			if after[table] != was && !shared {
				t.Errorf("%s 改到 %s", op.Name, table)
			}
		}
		before = after
	}
}

// snapshot 是每張表的內容。權杖的使用時間和稽核紀錄本來就會變。
func (r *rig) snapshot() map[string]string {
	r.t.Helper()
	rows, err := r.s.Pool.Query(r.t.Context(), "SELECT tablename::text FROM pg_tables WHERE schemaname = 'public'")
	if err != nil {
		r.t.Fatal(err)
	}
	tables, err := pgx.CollectRows(rows, pgx.RowTo[string])
	if err != nil {
		r.t.Fatal(err)
	}
	out := map[string]string{}
	for _, table := range tables {
		if table == "api_tokens" || table == "data_operation_audit_log" {
			continue
		}
		out[table] = testdb.One[string](r.t, r.s, fmt.Sprintf(`SELECT count(*)::text || md5(COALESCE(string_agg(to_jsonb(x)::text, ',' ORDER BY to_jsonb(x)::text), '')) FROM %q x`, table))
	}
	return out
}

// 帳本 API 自己加上的錯誤，狀態碼與內容也要寫在 OpenAPI。
func TestReviewRefusalsAreDocumented(t *testing.T) {
	r := newRig(t)
	missing := map[string][]string{}
	ops, _ := parseCatalog(catalog)
	for i, op := range ops {
		if !strings.Contains(op.Path, "/api/v1/ledger/") {
			continue
		}
		if i%40 == 0 {
			r.login(allScopes())
		}
		path := op.Path
		for strings.Contains(path, "{") {
			path = path[:strings.Index(path, "{")] + "missing" + path[strings.Index(path, "}")+1:]
		}
		probe := func(label, body string, headers ...string) {
			r.http(op.Method, path, body, headers...)
			if slices.ContainsFunc(r.last.contract, func(c string) bool { return c != "" }) {
				key := fmt.Sprintf("%s %d", label, r.last.status)
				missing[key] = append(missing[key], op.Name)
			}
		}
		probe("空白帳本", "", "X-Ledger-Id", " ,")
		probe("不是成員", "", "X-Ledger-Id", "someone-else")
		if op.Method != "GET" {
			probe("內容類型", "{}", "Content-Type", "text/plain")
		}
	}
	for label, names := range missing {
		t.Logf("%s：%d 個操作沒有寫進 OpenAPI，例如 %v", label, len(names), names[:min(3, len(names))])
	}
	if len(missing) > 0 {
		t.Error("有拒絕的回應沒有寫進文件")
	}
}
