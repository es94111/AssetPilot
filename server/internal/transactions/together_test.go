package transactions_test

import (
	"fmt"
	"math/rand/v2"
	"net/http/httptest"
	"sync"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/accounts"
	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/categories"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/imports"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
	"github.com/es94111/AssetPilot/server/internal/transactions"
)

// 同時批次修改、刪除、單筆修改、匯入、刪除帳戶與分類，選取順序相反，還有發票配對與 Webhook。
// 鎖以資料擁有者為準，所以共用帳本的兩個成員和同一個人的兩個裝置走同一條路。不能有 500，也不能留下指向已刪除資料的交易、只剩一半的轉帳，或和原交易分開的手續費。
func TestEverythingTogether(t *testing.T) {
	s := testdb.NewSize(t, testdb.Workers+3)
	e := prepare(t, s)
	e.API = testapi.New(t, s, func(_ *httpapi.Router, d *core.Deps) {
		d.Audit = audit.New(audit.Options{Store: d.Store, Env: d.Env, Now: d.Now, Log: d.Log})
	}, transactions.Register, transactions.RegisterBatch, accounts.Register, categories.Register, imports.Register)
	e.subscribe()
	testdb.Warm(t, s, testdb.Workers+3)
	r := rand.New(rand.NewPCG(58, 58))
	var mu sync.Mutex
	seen := map[string]int{} // 操作與狀態碼的次數
	for round := range 8 {
		tag := fmt.Sprint("r", round)
		testdb.Exec(t, s, `INSERT INTO accounts (id, user_id, name, category, account_type, currency, is_active) SELECT $1 || n, 'u', $1 || n, 'bank', '銀行', 'TWD', 1 FROM generate_series(1, 3) n`, tag)
		testdb.Exec(t, s, `INSERT INTO categories (id, user_id, name, type, color, parent_id) SELECT $1 || n, 'u', $1 || n, 'expense', '#112233', 'food' FROM generate_series(1, 3) n`, tag)
		testdb.Exec(t, s, `INSERT INTO expense_invoices (id, user_id, invoice_number, issue_date, issued_at, period, seller_name, seller_id, invoice_total, allocation_method)
			VALUES ($1, 'u', $1, '2026-01-02', '', '', '', '', $2, 'proportional')`, tag, 1000+round)
		var ids [6]string
		for i := range 4 {
			ids[i] = e.create(fmt.Sprintf(`{"type":"expense","amount":%d,"accountId":"card","fxFee":%d,"categoryId":"lunch","date":"2026-01-01"}`, 1000+round, i%2*5)).ID
		}
		p := testapi.Read[struct{ TransferOut, TransferIn struct{ ID string } }](t, e.Do("u", "POST", path+"/transfer", `{"fromId":"bank","toId":"cash","amount":5}`), 201)
		ids[4], ids[5] = p.TransferOut.ID, p.TransferIn.ID
		salt := r.IntN(1000)
		testdb.Together(testdb.Workers, func(i int) {
			n := i + salt
			a, b := ids[n%4], ids[(n+1+n/4%3)%6]
			account, category := fmt.Sprint(tag, 1+n%3), fmt.Sprint(tag, 1+n/3%3)
			method, url, body := "POST", path+"/batch-update", fmt.Sprintf(`{"ids":[%q,%q],"patch":{"date":"2026-01-02","accountId":%q}}`, a, b, account)
			switch i % 8 {
			case 1:
				body = fmt.Sprintf(`{"ids":[%q,%q],"patch":{"date":"2026-01-0%d","categoryId":%q}}`, b, a, 1+n%3, category)
			case 2:
				url, body = path+"/batch-delete", fmt.Sprintf(`{"ids":[%q,%q]}`, b, a)
			case 3:
				method, url, body = "PUT", path+"/"+a, fmt.Sprintf(`{"type":"expense","amount":7,"date":"2026-01-03","accountId":%q,"categoryId":%q,"fxFee":%d}`, account, category, n%2)
			case 4:
				method, url, body = "DELETE", "/api/accounts/"+account, ""
			case 5:
				method, url, body = "DELETE", "/api/categories/"+category, ""
			case 6:
				url, body = path+"/import", fmt.Sprintf(`{"autoCreate":true,"rows":[{"日期":"2026-01-02","類型":"支出","金額":"%d","帳戶":%q,"分類":"food > %s","備註":"%d-%d"}]}`, 1000+round, account, category, round, i)
			}
			w := httptest.NewRecorder()
			e.ServeHTTP(w, e.Request("u", method, url, body))
			mu.Lock()
			seen[fmt.Sprint([]string{"改帳戶", "改分類", "批次刪除", "單筆修改", "刪帳戶", "刪分類", "匯入", "改帳戶"}[i%8], w.Code)]++
			mu.Unlock()
			if w.Code >= 500 {
				t.Errorf("%s %s %s 得到 %d %s", method, url, body, w.Code, w.Body)
			}
		})
		for what, sql := range map[string]string{
			"帳戶不存在":       "account_id <> '' AND NOT EXISTS (SELECT 1 FROM accounts a WHERE a.id = t.account_id)",
			"分類不存在":       "category_id <> '' AND NOT EXISTS (SELECT 1 FROM categories c WHERE c.id = t.category_id)",
			"連動的另一筆不存在":   "linked_id <> '' AND NOT EXISTS (SELECT 1 FROM transactions o WHERE o.id = t.linked_id AND o.linked_id = t.id)",
			"手續費和原交易不在一起": "is_fx_fee = 1 AND EXISTS (SELECT 1 FROM transactions o WHERE o.id = t.linked_id AND (o.date, o.account_id, o.category_id) IS DISTINCT FROM (t.date, t.account_id, t.category_id))",
			"轉帳兩筆對不起來":    "type LIKE 'transfer%' AND EXISTS (SELECT 1 FROM transactions o WHERE o.id = t.linked_id AND (o.date, o.amount, o.transfer_to_account_id, o.account_id) IS DISTINCT FROM (t.date, t.amount, t.account_id, t.transfer_to_account_id))",
		} {
			if n := testdb.One[int](t, s, "SELECT count(*) FROM transactions t WHERE "+sql); n != 0 {
				t.Errorf("第 %d 輪：%d 筆%s", round, n, what)
			}
		}
	}
	if n := testdb.One[int](t, s, "SELECT count(*) FROM expense_invoices i WHERE transaction_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM transactions t WHERE t.id = i.transaction_id)"); n != 0 {
		t.Errorf("%d 張發票綁在已刪除的交易", n)
	}
	for _, op := range []string{"改帳戶", "改分類", "批次刪除", "單筆修改", "刪帳戶", "刪分類", "匯入"} {
		if seen[op+"200"] == 0 {
			t.Errorf("%s沒有成功過，這個測試沒有測到：%v", op, seen)
		}
	}
	t.Log(seen)
}
