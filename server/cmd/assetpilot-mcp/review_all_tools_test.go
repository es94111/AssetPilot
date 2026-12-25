package main

import (
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 133 個工具照 schema 填參數，至少各成功一次。新增類的操作做到新增、查回、修改、刪除。
func TestReviewEveryTool(t *testing.T) {
	r := newRig(t)
	c := r.basics()
	r.accountsAndCategories(c)
	r.transactions(c)
	r.login(allScopes())
	r.planning(c)
	r.login(allScopes())
	r.investments(c)
	r.login(allScopes())
	r.otherDomains(c)
	r.legacyV1(c)
	r.report()
	if len(r.out.unknown) > 0 {
		t.Errorf("沒有模擬的網址：%v", r.out.unknown)
	}
}

type things struct {
	bank, bank2, card, broker string
	food, lunch, dinner, pay  string
	tag                       string
	tw, us                    string
	usdAc                     string
}

func (r *rig) basics() *things {
	c := &things{}
	account := func(body obj) string { return r.id(r.write("createV1Account", obj{"body": body}), "account", "id") }
	c.bank = account(obj{"name": "銀行", "category": "bank", "initialBalance": 100000})
	c.bank2 = account(obj{"name": "第二銀行", "category": "bank", "initialBalance": 5000})
	c.card = account(obj{"name": "信用卡", "category": "credit_card", "linkedBankId": c.bank, "statementClosingDay": 5, "overseasFeeRate": 1.5})
	c.broker = account(obj{"name": "證券戶", "category": "securities", "initialBalance": 5000000})
	c.usdAc = account(obj{"name": "美元戶", "category": "bank", "currency": "USD"})
	category := func(body obj) string { return r.id(r.write("createV1Category", obj{"body": body}), "category", "id") }
	c.food = category(obj{"name": "餐飲費", "type": "expense", "color": "#112233"})
	c.lunch = category(obj{"name": "中餐", "type": "expense", "color": "#112233", "parentId": c.food})
	c.dinner = category(obj{"name": "晚飯", "type": "expense", "color": "#112233", "parentId": c.food})
	salary := category(obj{"name": "工作所得", "type": "income", "color": "#112233"})
	c.pay = category(obj{"name": "月薪", "type": "income", "color": "#112233", "parentId": salary})
	c.tag = r.id(r.write("createV1Tag", obj{"body": obj{"name": "出差"}}), "tag", "id")
	return c
}

func (r *rig) accountsAndCategories(c *things) {
	temp := r.id(r.write("createV1Account", obj{"body": obj{"name": "暫時"}}), "account", "id")
	r.write("updateV1Account", obj{"id": temp, "body": obj{"name": "改名"}})
	if got := r.must("ledgerGetAccountsId", obj{"id": temp}); at(got, "name") != "改名" {
		r.t.Errorf("帳戶改名後查回 %v", got)
	}
	r.write("deleteV1Account", obj{"id": temp})
	r.refused("ledgerGetAccountsId", obj{"id": temp}, 404)
	r.must("getV1Accounts", nil)
	r.must("ledgerGetAccountsIdCycles", obj{"id": c.card, "query": obj{"count": 3}})
	r.must("ledgerGetAccountHistory", obj{"id": c.bank, "query": obj{"months": 3}})
	r.must("ledgerGetRepaymentCards", obj{"id": c.bank})
	if got := r.write("ledgerCreateAccountsImport", obj{"body": obj{"rows": []obj{{"name": "匯入的帳戶", "category": "cash", "initialBalance": 10}}}}); at(got, "imported") != 1.0 {
		r.t.Errorf("匯入帳戶 %v", got)
	}

	other := r.id(r.write("createV1Category", obj{"body": obj{"name": "雜項支出", "type": "expense", "color": "#112233"}}), "category", "id")
	r.write("updateV1Category", obj{"id": other, "body": obj{"name": "雜支二"}})
	if got := r.must("ledgerGetCategoriesId", obj{"id": other}); at(got, "name") != "雜支二" {
		r.t.Errorf("分類改名後查回 %v", got)
	}
	r.write("ledgerCreateCategoriesReorder", obj{"body": obj{"scope": "children:" + c.food, "items": []obj{{"id": c.lunch, "sortOrder": 2}, {"id": c.dinner, "sortOrder": 1}}}})
	r.write("deleteV1Category", obj{"id": other})
	if got := r.write("ledgerCreateCategoriesImport", obj{"body": obj{"rows": []obj{{"name": "匯入分類", "type": "支出", "color": "#123456"}}}}); at(got, "imported") != 1.0 {
		r.t.Errorf("匯入分類 %v", got)
	}
	r.write("ledgerCreateCategoriesRestoreDefaults", nil)
	r.must("getV1Categories", nil)

	spare := r.id(r.write("createV1Tag", obj{"body": obj{"name": "暫時"}}), "tag", "id")
	r.write("updateV1Tag", obj{"id": spare, "body": obj{"name": "改名", "color": "#abcdef", "isActive": false}})
	if got := find(at(r.must("getV1Tags", nil), "tags"), "id", spare); got["name"] != "改名" || got["isActive"] != false {
		r.t.Errorf("標籤修改後查回 %v", got)
	}
	r.write("deleteV1Tag", obj{"id": spare})
}

func (r *rig) transactions(c *things) {
	body := obj{"type": "expense", "amount": 120, "date": "2026-12-10", "categoryId": c.lunch, "accountId": c.bank, "note": "午餐"}
	tx := r.id(r.write("ledgerCreateTransaction", obj{"body": body}), "id")
	got := r.must("ledgerGetTransactionsTxid", obj{"txId": tx})
	if at(got, "amount") != 120.0 || at(got, "note") != "午餐" {
		r.t.Errorf("新增後查回 %v", got)
	}
	change := obj{"type": "expense", "originalAmount": 130, "currency": "TWD", "fxRate": 1, "date": "2026-12-11", "categoryId": c.lunch, "accountId": c.bank, "note": "改過", "excludeFromStats": false, "tagIds": []string{c.tag}, "expectedUpdatedAt": at(got, "updatedAt")}
	r.write("ledgerUpdateTransaction", obj{"txId": tx, "body": change})
	r.refused("ledgerUpdateTransaction", confirmed(obj{"txId": tx, "body": change}), 409)
	r.must("ledgerGetTransactions", nil)
	filtered := r.must("ledgerGetTransactions", obj{"query": obj{"dateFrom": "2026-12-01", "dateTo": "2026-12-31", "type": "expense", "categoryId": c.lunch, "accountId": c.bank,
		"keyword": "改過", "summary": "1", "mergeTransfers": "1", "includeLinkedInvoice": "1", "tagIds": c.tag, "tagMode": "all", "page": 1, "limit": 5, "sort": "amount_desc", "excludeTransfer": "1"}})
	if at(filtered, "total") != 1.0 {
		r.t.Errorf("篩選後 %v", filtered)
	}
	stats := r.must("ledgerGetTagsStats", obj{"query": obj{"tagIds": []string{c.tag}, "tagMode": "any", "dateFrom": "2026-12-01"}})
	if at(stats, "combined", "expense") != 130.0 {
		r.t.Errorf("標籤統計 %v", stats)
	}
	two := r.id(r.write("ledgerCreateTransaction", obj{"body": obj{"type": "expense", "amount": 50, "date": "2026-12-12", "categoryId": c.dinner, "accountId": c.bank}}), "id")
	r.write("ledgerCreateTransactionsBatchTags", obj{"body": obj{"action": "add", "ids": []string{tx, two}, "tagIds": []string{c.tag}}})
	r.write("ledgerBatchUpdateTransactions", obj{"body": obj{"ids": []string{tx, two}, "patch": obj{"categoryId": c.dinner, "date": "2026-12-13"}}})
	pair := r.write("ledgerCreateTransfer", obj{"body": obj{"fromAccountId": c.bank, "toAccountId": c.bank2, "amount": 100, "date": "2026-12-14"}})
	r.write("ledgerDeleteTransaction", obj{"txId": r.id(pair, "transferOut", "id")})

	attachment := r.id(r.upload(tx), "attachments", 0, "id")
	r.must("ledgerGetTransactionsTxidAttachments", obj{"txId": tx})
	r.must("ledgerGetTransactionsTxid", obj{"txId": tx})
	r.must("ledgerGetTransactionsAttachmentsStorage", nil)
	r.write("ledgerDeleteTransactionsTxidAttachmentsAttachmentid", obj{"txId": tx, "attachmentId": attachment})

	r.write("ledgerBatchDeleteTransactions", obj{"body": obj{"ids": []string{two}}})
	if got := r.write("ledgerImportTransactions", obj{"body": obj{"autoCreate": true, "rows": []obj{{"date": "2026-12-01", "type": "支出", "amount": 66, "category": "中餐", "account": "銀行", "note": "匯入"}}}}); at(got, "imported") != 1.0 {
		r.t.Errorf("匯入交易 %v", got)
	}
	r.must("ledgerGetImportsProgress", nil)
	r.must("ledgerGetTransactionCategorySuggestions", obj{"query": obj{"type": "expense", "note": "午餐"}})

	testdb.Exec(r.t, r.s, "UPDATE transactions SET note_ai_modified = 1, pre_ai_note = '原本的備註', ai_created = 1 WHERE id = $1", tx)
	preview := r.must("ledgerPreviewAiNoteRestore", obj{"txId": tx})
	r.write("ledgerRestoreAiNote", obj{"txId": tx, "body": obj{"expectedUpdatedAt": at(preview, "updatedAt")}})
	r.write("ledgerRestoreAiCreatedTransaction", obj{"txId": tx})
	r.refused("ledgerGetTransactionsTxid", obj{"txId": tx}, 404)

	r.write("ledgerCreateTransaction", obj{"body": obj{"type": "expense", "amount": 900, "date": "2026-12-15", "categoryId": c.lunch, "accountId": c.card}})
	paid := r.write("ledgerCreditCardRepayment", obj{"body": obj{"fromAccountId": c.bank, "totalAmount": 400, "date": "2026-12-16"}})
	r.t.Logf("還款回應 %v", paid)
	summary, _ := at(paid, "summaryId").(string)
	if summary == "" {
		summary = r.id(paid, "summary", "id")
	}
	r.must("ledgerGetCreditCardRepaymentSummary", obj{"id": summary})
}

func (r *rig) planning(c *things) {
	budget := r.id(r.write("ledgerCreateBudget", obj{"body": obj{"amount": 3000, "yearMonth": "2026-12", "categoryId": c.food}}), "id")
	r.write("ledgerUpdateBudgetsId", obj{"id": budget, "body": obj{"amount": 3500, "yearMonth": "2026-12", "categoryId": c.food}})
	if got := r.must("ledgerGetBudgetsId", obj{"id": budget}); at(got, "amount") != 3500.0 {
		r.t.Errorf("預算 %v", got)
	}
	r.must("ledgerGetBudgets", obj{"query": obj{"yearMonth": "2026-12"}})
	r.must("getV1Budgets", obj{"query": obj{"yearMonth": "2026-12"}})
	r.write("ledgerDeleteBudget", obj{"id": budget})

	goal := obj{"name": "旅費", "targetAmount": 50000, "targetDate": "2027-12-31", "accountId": c.bank}
	goalID := r.id(r.write("ledgerCreateSavingsGoal", obj{"body": goal}), "id")
	goal["targetAmount"], goal["categoryId"] = 60000, nil
	r.write("ledgerUpdateSavingsGoal", obj{"id": goalID, "body": goal})
	if got := r.must("ledgerGetSavingsGoal", obj{"id": goalID}); at(got, "targetAmount") != 60000.0 {
		r.t.Errorf("目標 %v", got)
	}
	r.must("ledgerGetSavingsGoals", nil)
	r.must("ledgerGetDashboard", nil) // 有目標時才有提醒
	r.write("ledgerDeleteSavingsGoal", obj{"id": goalID})

	plan := obj{"name": "車貸", "principal": 120000, "annualRatePercent": 2.5, "periods": 12, "startDate": "2026-12-01", "accountId": c.bank}
	planID := r.id(r.write("ledgerCreateRepaymentPlan", obj{"body": plan}), "id")
	plan["periods"] = 24
	r.write("ledgerUpdateRepaymentPlan", obj{"id": planID, "body": plan})
	if got := r.must("ledgerGetRepaymentPlan", obj{"id": planID}); at(got, "periods") != 24.0 {
		r.t.Errorf("還款計畫 %v", got)
	}
	r.must("ledgerGetRepaymentPlans", nil)
	r.write("ledgerDeleteRepaymentPlan", obj{"id": planID})

	rec := obj{"type": "expense", "amount": 500, "categoryId": c.lunch, "accountId": c.bank, "frequency": "monthly", "startDate": "2026-12-20", "note": "訂閱"}
	recID := r.id(r.write("ledgerCreateRecurring", obj{"body": rec}), "id")
	rec["amount"], rec["currency"], rec["fxRate"], rec["fxFee"] = 600, "TWD", "1", nil
	r.write("ledgerUpdateRecurring", obj{"id": recID, "body": rec})
	if got := find(r.must("ledgerGetRecurring", nil), "id", recID); got["amount"] != 600.0 {
		r.t.Errorf("固定收支 %v", got)
	}
	if got := r.write("ledgerProcessRecurring", nil); at(got, "generated") != 1.0 {
		r.t.Errorf("執行固定收支 %v", got)
	}
	r.write("ledgerToggleRecurring", obj{"id": recID})
	r.must("getV1Recurring", nil)
	r.must("ledgerGetCalendar", obj{"query": obj{"date": "2026-12-15", "view": "month", "weekStart": "monday"}})
	r.write("ledgerDeleteRecurring", obj{"id": recID})

	for _, month := range []string{"10", "11", "12"} {
		r.write("ledgerCreateTransaction", obj{"body": obj{"type": "expense", "amount": 777, "date": "2026-" + month + "-20", "categoryId": c.dinner, "accountId": c.bank, "note": "健身房"}})
	}
	suggested := r.must("ledgerGetRecurringSuggestions", nil)
	r.write("ledgerDismissRecurringSuggestion", obj{"body": obj{"signature": r.id(suggested, "suggestions", 0, "signature")}})
}

func (r *rig) investments(c *things) {
	c.tw = r.id(r.write("ledgerCreateStock", obj{"body": obj{"symbol": "2330", "name": "台積電", "market": "TW"}}), "id")
	c.us = r.id(r.write("ledgerCreateStock", obj{"body": obj{"symbol": "AAPL", "name": "Apple", "market": "US"}}), "id")
	r.write("ledgerUpdateStock", obj{"id": c.tw, "body": obj{"currentPrice": 1000}})
	trade := func(kind, date string, shares, price float64) string {
		return r.id(r.write("ledgerCreateStockTransaction", obj{"body": obj{"stockId": c.tw, "date": date, "type": kind, "shares": shares, "price": price, "accountId": c.broker}}), "id")
	}
	buy := trade("buy", "2026-11-02", 2000, 900)
	trade("sell", "2026-12-02", 1000, 1000)
	extra := trade("buy", "2026-12-03", 10, 900)
	r.write("ledgerUpdateStockTransaction", obj{"id": buy, "body": obj{"date": "2026-11-03", "type": "buy", "shares": 2000, "price": 890, "fee": nil, "tax": nil, "accountId": c.broker, "note": "改價"}})
	r.write("ledgerDeleteStockTransaction", obj{"id": extra})
	r.write("ledgerBatchDeleteStockTransactions", obj{"body": obj{"ids": []string{trade("buy", "2026-12-04", 5, 900)}}})
	r.must("ledgerGetStockTransactions", nil)
	page := r.must("ledgerGetStockTransactions", obj{"query": obj{"stockId": c.tw, "page": 1, "pageSize": 1, "sortBy": "date", "sortDir": "asc"}})
	if at(page, "total") != 2.0 {
		r.t.Errorf("股票交易 %v", page)
	}
	if got := r.write("ledgerImportStockTransactions", obj{"body": obj{"rows": []obj{{"date": "2026-12-05", "market": "US", "symbol": "AAPL", "type": "買進", "shares": 3, "price": 150}}}}); at(got, "imported") != 1.0 {
		r.t.Errorf("匯入股票交易 %v", got)
	}
	r.must("ledgerGetStocks", nil)
	r.must("ledgerGetStockRealized", obj{"query": obj{"stockId": c.tw}})
	r.must("ledgerGetStockRealizedPl", nil)
	r.must("ledgerGetStockPerformance", nil)
	r.must("ledgerGetStockPerformance", obj{"query": obj{"from": "2026-11-01", "to": "2026-12-20", "baseCurrency": "USD", "market": "TW", "format": "json"}})

	dividend := func(date string) string {
		return r.id(r.write("ledgerCreateStockDividend", obj{"body": obj{"stockId": c.tw, "date": date, "cashDividend": 5000, "accountId": c.broker}}), "id")
	}
	one, two := dividend("2026-12-08"), dividend("2026-12-09")
	r.write("ledgerUpdateStockDividend", obj{"id": one, "body": obj{"date": "2026-12-08", "cashDividend": 6000, "stockDividendShares": 0, "accountId": c.broker, "note": nil, "reinvest": false}})
	r.must("ledgerGetStockDividends", nil)
	if got := r.must("ledgerGetStockDividends", obj{"query": obj{"page": 1, "pageSize": 10}}); at(got, "total") != 2.0 {
		r.t.Errorf("股利 %v", got)
	}
	r.write("ledgerDeleteStockDividend", obj{"id": one})
	r.write("ledgerBatchDeleteStockDividends", obj{"body": obj{"ids": []string{two}}})
	if got := r.write("ledgerImportStockDividends", obj{"body": obj{"rows": []obj{{"date": "2026-12-06", "symbol": "2330", "cashDividend": 100, "accountName": "證券戶"}}}}); at(got, "imported") != 1.0 {
		r.t.Errorf("匯入股利 %v", got)
	}
	r.t.Logf("同步股利 %v", r.write("ledgerSyncStockDividends", obj{"query": obj{"year": 2026}}))

	plan := obj{"stockId": c.tw, "amount": 3000, "frequency": "monthly", "startDate": "2026-12-20", "accountId": c.broker}
	planID := r.id(r.write("ledgerCreateStockRecurring", obj{"body": plan}), "id")
	plan["amount"], plan["note"] = 5000, "加碼"
	r.write("ledgerUpdateStockRecurring", obj{"id": planID, "body": plan})
	if got := find(r.must("ledgerGetStockRecurring", nil), "id", planID); got["amount"] != 5000.0 {
		r.t.Errorf("定期定額 %v", got)
	}
	r.t.Logf("執行定期定額 %v", r.write("ledgerProcessStockRecurring", nil))
	r.write("ledgerToggleStockRecurring", obj{"id": planID})
	r.write("ledgerDeleteStockRecurring", obj{"id": planID})

	r.must("ledgerGetStockSettings", nil)
	r.write("ledgerUpdateStockSettings", obj{"body": obj{"feeDiscount": 0.6}})
	r.must("ledgerGetStocksQuote", obj{"query": obj{"symbol": "2330"}})
	r.must("ledgerGetStocksQuote", obj{"query": obj{"symbol": "AAPL", "market": "US"}})
	r.write("ledgerCreateStocksBatchFetch", obj{"body": obj{"stockIds": []string{c.tw, c.us}}})
	r.write("ledgerBatchUpdateStockPrice", obj{"body": obj{"updates": []obj{{"stockId": c.tw, "currentPrice": 1010}}}})
	r.must("ledgerGetStockPriceHistory", obj{"id": c.tw, "query": obj{"from": "2026-11-01", "to": "2026-12-20"}})
	r.write("ledgerDeleteStock", obj{"id": c.us})
	r.write("ledgerCreateStock", obj{"body": obj{"symbol": "2317"}})
	if got := r.write("ledgerCleanupStocks", nil); at(got, "deleted") != 1.0 {
		r.t.Errorf("清除股票 %v", got)
	}
}

func (r *rig) otherDomains(c *things) {
	r.must("ledgerGetExchangeRates", nil)
	r.write("ledgerSetExchangeRates", obj{"body": obj{"rates": []obj{{"currency": "USD", "rateToTwd": 32}, {"currency": "JPY", "rateToTwd": 0.2}}}})
	r.write("ledgerUpdateExchangeRatesCurrency", obj{"currency": "USD", "body": obj{"rateToTwd": 31.5}})
	if got := r.must("ledgerGetExchangeRatesCurrency", obj{"currency": "USD"}); at(got, "rateToTwd") != 31.5 {
		r.t.Errorf("匯率 %v", got)
	}
	r.write("ledgerDeleteExchangeRatesCurrency", obj{"currency": "JPY"})
	r.write("ledgerRefreshExchangeRates", obj{"body": obj{"currencies": []string{"USD"}}})
	r.write("ledgerRefreshExchangeRates", nil)
	r.write("ledgerUpdateExchangeRateSettings", obj{"body": obj{"autoUpdate": true}})

	profile := obj{"columns": obj{"date": "日期", "amount": "金額", "description": "摘要"}}
	profileID := r.id(r.write("ledgerCreateReconciliationProfiles", obj{"body": obj{"name": "我的銀行", "profile": profile}}), "profile", "id")
	r.must("ledgerGetReconciliationProfiles", nil)
	session := r.id(r.write("ledgerCreateReconciliationImport", obj{"body": obj{"accountId": c.bank, "profileId": profileID, "filename": "a.csv", "format": "csv",
		"content": "日期,金額,摘要\n2026-12-10,-120,午餐\n2026-12-11,-5,不明\n"}}), "sessionId")
	r.must("ledgerGetReconciliationSessions", obj{"query": obj{"limit": 5}})
	r.must("ledgerGetReconciliationSessionsSessionid", obj{"sessionId": session})
	r.write("ledgerDeleteReconciliationProfiles", obj{"query": obj{"id": profileID}})

	r.must("ledgerGetHome", obj{"query": obj{"yearMonth": "2026-12"}})
	r.must("ledgerGetNetWorth", obj{"query": obj{"months": 6}})
	r.must("ledgerGetReports", nil)
	r.must("ledgerGetReports", obj{"query": obj{"type": "expense", "from": "2026-12-01", "to": "2026-12-31", "baseCurrency": "USD", "include": "infoBoard", "compare": "1"}})
}

func (r *rig) legacyV1(c *things) {
	r.must("getV1Ledgers", nil)
	r.must("getV1Me", nil)
	r.must("getV1StatsSummary", obj{"query": obj{"from": "2026-12-01", "to": "2026-12-31"}})
	tx := r.id(r.write("createV1Transaction", obj{"body": obj{"type": "expense", "amount": 300, "date": "2026-12-05", "accountId": c.bank, "note": "便當"}}), "transaction", "id")
	r.write("updateV1ExpenseCategory", obj{"id": tx, "body": obj{"categoryId": c.lunch, "expectedCategoryId": nil}})
	r.write("updateV1Transaction", obj{"id": tx, "body": obj{"type": "expense", "originalAmount": 300, "currency": "TWD", "fxRate": nil, "date": "2026-12-05", "accountId": c.bank, "categoryId": c.lunch, "note": "改", "excludeFromStats": false}})
	r.must("getV1Transaction", obj{"id": tx})
	r.must("getV1Transactions", obj{"query": obj{"dateFrom": "2026-12-01", "uncategorized": false, "limit": 2}})
	r.write("getV1BankBackfillCategorySuggestions", obj{"body": obj{"items": []obj{{"key": "a", "merchant": "健身房", "date": "2026-12-20"}}}})

	if status, reply := r.http("PUT", "/api/v1/invoices/settings", `{"token":"inv_fixture_token","allocationMethod":"proportional"}`); status != 200 {
		r.t.Fatalf("連接發票存摺 %d %s", status, reply)
	}
	r.write("syncV1Invoices", obj{"body": obj{"period": "11512"}})
	list := r.must("getV1Invoices", obj{"query": obj{"page": 1, "limit": 10}})
	invoice := r.id(list, "invoices", 0, "id")
	detail := r.must("getV1Invoice", obj{"id": invoice})
	r.write("patchV1Invoice", obj{"id": invoice, "body": obj{"transactionId": nil}})
	r.must("getV1InvoiceCandidates", obj{"id": invoice, "query": obj{"date": "2026-12-05"}})
	r.write("patchV1Invoice", obj{"id": invoice, "body": obj{"ignored": true}})
	r.write("patchV1Invoice", obj{"id": invoice, "body": obj{"ignored": false}})
	r.write("patchV1Invoice", obj{"id": invoice, "body": obj{"transactionId": tx}})
	item := r.id(firstNonNil(at(detail, "invoice", "items"), at(detail, "items")), 0, "id")
	r.write("patchV1Invoice", obj{"id": invoice, "body": obj{"itemCategories": []obj{{"id": item, "categoryId": c.dinner}}}})
	r.write("patchV1Invoice", obj{"id": invoice, "body": obj{"allocationMethod": "manual", "voucherAmount": 0, "items": []obj{{"id": item, "categoryId": nil, "manualAmount": 300}}}})
	r.write("deleteV1Transaction", obj{"id": tx})
	r.refused("getV1Transaction", obj{"id": tx}, 404)
}

func firstNonNil(values ...any) any {
	for _, v := range values {
		if v != nil {
			return v
		}
	}
	panic("都沒有內容")
}
