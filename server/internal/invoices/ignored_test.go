package invoices

import (
	"fmt"
	"net/http"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func (s *site) counts() string {
	s.t.Helper()
	c := s.call("u1", "GET", "/api/invoices", nil, 200)["counts"].(obj)
	return fmt.Sprint(c["total"], c["linked"], c["unlinked"], c["pending"])
}

// 不處理的發票要一直留在「不處理」，直到使用者自己改變主意。
func TestIgnored(t *testing.T) {
	s := newSite(t)
	s.load(receipt(1, "2026-11-08", 120, item("食材", "120")), receipt(2, "2026-11-07", 150, item("紙巾", "150")))
	id, other := s.invoice(1), s.invoice(2)
	still := func(when string) {
		t.Helper()
		if d := s.detail(id); d["ignored"] != true || d["transactionId"] != nil || d["paidAmount"] != nil {
			t.Errorf("%s之後得到 %v", when, d)
		}
	}
	if d := s.detail(id); d["ignored"] != false {
		t.Errorf("新的發票得到 %v", d)
	}
	if d := s.patch(id, obj{"ignored": false}, 200); d["matchReason"] != "no_match" { // 本來就要處理，什麼都不改
		t.Errorf("沒有不處理就取消得到 %v", d)
	}
	for _, body := range []obj{{"ignored": nil}, {"ignored": "true"}, {"ignored": true, "transactionId": nil}, {"ignored": true, "voucherAmount": 1}} {
		s.refuse(id, body, 400, "ValidationError")
	}
	s.call("u2", "PATCH", "/api/invoices/"+id, obj{"ignored": true}, 404)
	if d := s.patch(id, obj{"ignored": true}, 200); d["ignored"] != true || d["bindingStatus"] != "unlinked" {
		t.Errorf("不處理得到 %v", d)
	}
	s.patch(id, obj{"ignored": true}, 200) // 重送結果相同
	if got := s.counts(); got != "2 0 2 1" {
		t.Errorf("數量是 %s", got)
	}

	// 每 10 秒的補配對、同一天同金額的新支出、修改與刪除、別張發票的綁定、再同步一次，都不能清掉。
	env := s.d.Env
	s.d.Env = config.FromMap(map[string]string{"ASSETPILOT_GO_JOBS": "invoice-match"})
	From(s.d).RetryMatches(t.Context())
	s.d.Env = env
	still("補配對")
	s.expense("u1", "same", "2026-11-08", 120)
	still("記了同金額的支出")
	testdb.Exec(t, s.db, "UPDATE transactions SET amount = 121 WHERE id = 'same'")
	testdb.Exec(t, s.db, "UPDATE transactions SET amount = 120 WHERE id = 'same'")
	still("修改支出")
	s.patch(other, obj{"transactionId": "same"}, 200)
	s.patch(other, obj{"transactionId": nil}, 200)
	still("別張綁定又解除")
	s.sync("u1")
	still("再次同步")
	line := s.detail(id)["items"].([]any)[0].(obj)["id"]
	allocation := func(voucher any, covered bool) obj {
		return obj{"allocationMethod": "manual", "voucherAmount": voucher, "fullyVoucherCovered": covered, "items": []obj{{"id": line, "categoryId": nil, "manualAmount": nil}}}
	}
	s.patch(id, allocation(nil, false), 200)
	still("改分攤方式")
	s.patch(id, allocation(120, true), 200)
	s.patch(id, allocation(nil, false), 200)
	still("標成全額折抵又取消")
	testdb.Exec(t, s.db, "DELETE FROM transactions WHERE id = 'same'")
	still("刪除支出")

	if d := s.patch(id, obj{"ignored": false}, 200); d["ignored"] != false || d["matchReason"] != "released" {
		t.Errorf("放回待確認得到 %v", d)
	}
	s.expense("u1", "same", "2026-11-08", 120)
	if d := s.detail(id); d["transactionId"] != nil { // 使用者決定過，不替他綁
		t.Errorf("放回之後自動綁定：%v", d)
	}

	// 綁定就是決定要處理，解除之後回到待確認。已經綁定的不能直接不處理。
	s.patch(id, obj{"ignored": true}, 200)
	if d := s.patch(id, obj{"transactionId": "same"}, 200); d["ignored"] != false || d["allocationStatus"] == "unlinked" {
		t.Errorf("綁定不處理的發票得到 %v", d)
	}
	s.refuse(id, obj{"ignored": true}, 409, "InvoiceAlreadyLinked")
	s.patch(id, obj{"ignored": false}, 200)
	if d := s.patch(id, obj{"transactionId": nil}, 200); d["ignored"] != false {
		t.Errorf("解除綁定得到 %v", d)
	}
	s.patch(id, obj{"transactionId": "same"}, 200)
	testdb.Exec(t, s.db, "DELETE FROM transactions WHERE id = 'same'")
	if d := s.detail(id); d["ignored"] != false || s.counts() != "2 0 2 2" { // 留下的綁定金額不能當成不處理
		t.Errorf("刪除綁定的支出得到 %v、%s", d, s.counts())
	}
}

// 記在 retry_match_at 會被清掉，所以 ignored 用綁定金額。資料庫函式改變時，這個測試會提醒重新確認。
func TestRetryMatchAtCannotHoldTheChoice(t *testing.T) {
	s := newSite(t)
	s.load(receipt(1, "2026-11-08", 120))
	testdb.Exec(t, s.db, "UPDATE expense_invoices SET auto_match_blocked = TRUE, retry_match_at = 9007199254740991")
	s.d.Env = config.FromMap(map[string]string{"ASSETPILOT_GO_JOBS": "invoice-match"})
	From(s.d).RetryMatches(t.Context())
	if n := testdb.One[int](t, s.db, "SELECT count(*) FROM expense_invoices WHERE retry_match_at IS NOT NULL"); n != 0 {
		t.Error("補配對不再清掉 retry_match_at，請重新確認 ignored 的存法")
	}
}

// 一個人按不處理、另一台同時綁定，只能有一種結果，不能又綁定又不處理。
//
// 沒有不上鎖的對照組：寫入時會再確認一次還沒綁定，少了發票鎖也不會兩個都成立。
func TestIgnoringWhileBinding(t *testing.T) {
	db := testdb.NewSize(t, testdb.Workers)
	testdb.User(t, db, "u1")
	s := open(t, db, nil)
	s.expense("u1", "pay", "2026-11-08", 120)
	s.load(receipt(1, "2026-11-07", 150))
	id := s.invoice(1)
	testdb.Warm(t, db, testdb.Workers)
	got := testdb.Statuses(testdb.Contend(t, db, s, func(i int) *http.Request {
		body := `{"ignored":true}`
		if i == 0 {
			body = `{"transactionId":"pay"}`
		}
		return s.Request("u1", "PATCH", "/api/invoices/"+id, body)
	}))
	if d := s.detail(id); got[200]+got[409] != testdb.Workers || d["transactionId"] != "pay" || d["ignored"] != false {
		t.Errorf("狀態碼 %v，得到 %v", got, d)
	}
}
