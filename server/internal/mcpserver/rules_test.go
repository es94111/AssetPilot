package mcpserver

import (
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 預算已用的金額和預算頁相同：父分類包含子分類的支出。
func TestBudgetIncludesSubcategories(t *testing.T) {
	s := setup(t, testdb.New(t))
	seed(s)
	spent := func(categories string) float64 {
		return testdb.One[float64](t, s.db, `SELECT COALESCE(SUM(twd_amount), 0)::float8 FROM transactions
			WHERE user_id = 'u' AND type = 'expense' AND date LIKE '2026-11%' AND exclude_from_stats = 0 AND category_id IN (`+categories+")")
	}
	items := s.must("read", "list_budgets", obj{"yearMonth": "2026-11"})["items"].([]any)
	if len(items) != 1 {
		t.Fatalf("得到 %v", items)
	}
	if got, want := items[0].(obj)["used"], spent("'food', 'lunch'"); got != want || want <= spent("'food'") {
		t.Errorf("已用 %v，應為 %v（只算父分類是 %v）", got, want, spent("'food'"))
	}
}

// 冪等鍵過期後是新的一筆，回傳的也是新的結果，之後再重送就沿用新的。
func TestExpiredKey(t *testing.T) {
	s := setup(t, testdb.New(t))
	seed(s)
	create := func(note string) string {
		return s.must("u", "create_transaction", obj{"type": "expense", "amount": 5, "accountId": "bank", "note": note, "idempotencyKey": "k"})["id"].(string)
	}
	first := create("第一筆")
	if again := create("重送"); again != first {
		t.Fatalf("24 小時內重送應拿到第一筆，得到 %s", again)
	}
	s.clock.Add((idempotencyTTL + time.Second).Milliseconds())
	second := create("第二筆")
	if second == first || s.text("SELECT note FROM transactions WHERE id = $1", second) != "第二筆" {
		t.Errorf("過期後應新增並回傳第二筆，得到 %s", second)
	}
	if again := create("重送"); again != second || s.count("transactions WHERE note IN ('第一筆', '第二筆', '重送')") != 2 {
		t.Errorf("再重送應拿到第二筆，得到 %s", again)
	}
}

func TestRepaymentDateMustBeReadable(t *testing.T) {
	s := setup(t, testdb.New(t))
	seed(s)
	for _, date := range []string{"明天", "2026-02-30", "x"} {
		s.refuse("u", "create_credit_card_repayment", obj{"fromAccountId": "bank", "totalAmount": 100, "date": date}, "日期格式無效")
	}
	if s.count("credit_card_repayment_summaries") != 0 {
		t.Error("被拒絕的還款寫入了資料")
	}
}

// AI 記的帳和改的備註也要通知訂閱者。轉帳和重送不通知，和網頁相同。
func TestWebhookEvents(t *testing.T) {
	s := setup(t, testdb.New(t))
	seed(s)
	args := obj{"type": "expense", "amount": 5, "accountId": "bank", "idempotencyKey": "k"}
	id := s.must("u", "create_transaction", args)["id"].(string)
	s.must("u", "create_transaction", args)
	s.must("u", "create_transaction", obj{"type": "transfer", "amount": 5, "fromAccountId": "bank", "toAccountId": "card1"})
	s.must("u", "update_transaction_note", obj{"transactionId": id, "note": "新備註"})
	got := s.text("SELECT string_agg(event_type || ' ' || (payload::jsonb #>> '{data,id}') || ' ' || (payload::jsonb #>> '{data,note}'), '|' ORDER BY event_type) FROM webhook_deliveries WHERE user_id = 'u'")
	if want := strings.Join([]string{"transaction.created " + id + " ", "transaction.updated " + id + " 新備註"}, "|"); got != want {
		t.Errorf("得到 %s\n應為 %s", got, want)
	}
}

// 正式站的交易帳戶不可以是 NULL。MCP 省略帳戶時自動代入唯一的帳戶，沒有帳戶或有好幾個時拒絕，不會留下沒有帳戶的交易。
func TestCreateInLegacyDatabase(t *testing.T) {
	s := setup(t, testdb.NewLegacy(t, 5))
	income := obj{"type": "income", "amount": 5}
	s.refuse("u", "create_transaction", income, errAccount.Error())
	s.account("u", "bank", "bank", "銀行", "TWD", 1000, "")
	first := s.must("u", "create_transaction", income)["id"].(string)
	s.account("u", "cash", "cash", "現金", "TWD", 0, "")
	s.refuse("u", "create_transaction", income, "使用者名下有多個帳戶，請指定 accountId")
	s.must("u", "create_transaction", obj{"type": "transfer", "amount": 5, "fromAccountId": "bank", "toAccountId": "cash"})
	s.must("u", "update_transaction_note", obj{"transactionId": first, "note": "薪水"})
	if got := s.text("SELECT string_agg(concat_ws('|', type, account_id, transfer_to_account_id, note), ' ' ORDER BY type) FROM transactions"); got != "income|bank||薪水 transfer_in|cash|bank|轉帳 transfer_out|bank|cash|轉帳" {
		t.Error(got)
	}
}
