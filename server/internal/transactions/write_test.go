package transactions_test

import (
	"errors"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/testdb"
	"github.com/es94111/AssetPilot/server/internal/transactions"
)

func (e env) insert(in transactions.IncomeExpenseInput) transactions.IncomeExpenseResult {
	e.t.Helper()
	var out transactions.IncomeExpenseResult
	e.must(e.inTx(func(tx pgx.Tx) (err error) {
		if err := transactions.Lock(e.t.Context(), tx, in.OwnerID); err != nil {
			return err
		}
		out, err = transactions.InsertIncomeExpense(e.t.Context(), tx, now, in)
		return err
	}))
	return out
}

func (e env) pair(in transactions.TransferInput) transactions.TransferPair {
	e.t.Helper()
	var out transactions.TransferPair
	e.must(e.inTx(func(tx pgx.Tx) (err error) {
		out, err = transactions.InsertTransferPair(e.t.Context(), tx, now, in)
		return err
	}))
	return out
}

func expense(ref string) transactions.IncomeExpenseInput {
	return transactions.IncomeExpenseInput{
		OwnerID: "u", Type: "expense", TWD: 320, Currency: "USD", OriginalAmount: 10, FXRate: "32", FXFee: 5,
		Date: "2026-07-25", CategoryID: "lunch", AccountID: "card", Note: "海外", ExcludeFromStats: true, AICreated: true, ClientRef: ref,
	}
}

func transfer(ref string) transactions.TransferInput {
	return transactions.TransferInput{
		OwnerID: "u", FromAccountID: "bank", ToAccountID: "cash", FromCurrency: "USD", ToCurrency: "USD", TWD: 320,
		OriginalAmount: 10, FXRate: "32", Date: "2026-07-25", Note: "轉帳", AICreated: true, ClientRef: ref,
	}
}

// 每一欄都要和 Node 寫入的相同。
func TestInsertWritesEveryColumn(t *testing.T) {
	e := setup(t)
	got := e.insert(expense(ref("a")))
	if got.FeeID == nil || !got.Inserted || got.TWD != 320 || got.FXFee != 5 || got.UpdatedAt != now {
		t.Fatalf("%+v", got)
	}
	main := map[string]any{
		"id": got.ID, "user_id": "u", "type": "expense", "amount": 320, "currency": "USD", "original_amount": 10, "fx_rate": "32",
		"fx_fee": 0, "twd_amount": 320, "date": "2026-07-25", "category_id": "lunch", "account_id": "card",
		"transfer_to_account_id": "", "note": "海外", "tags": "[]", "exclude_from_stats": 1, "linked_id": *got.FeeID,
		"source_recurring_id": "", "scheduled_date": "", "is_fx_fee": 0, "ai_created": 1, "note_ai_modified": 0,
		"pre_ai_note": "", "repayment_summary_id": "", "client_ref": ref("a"), "created_at": now, "updated_at": now,
	}
	if testdb.Legacy() { // 只有舊結構才有這一欄，程式沒有用到
		main["to_account_id"] = nil
	}
	e.wantRow(got.ID, main)
	if n := len(e.row(got.ID)); n != len(main) {
		t.Errorf("資料表有 %d 欄，只核對了 %d 欄", n, len(main))
	}
	fee := map[string]any{
		"id": *got.FeeID, "amount": 5, "original_amount": 5, "twd_amount": 5, "currency": "TWD", "fx_rate": "1",
		"note": transactions.FXFeeNote, "linked_id": got.ID, "is_fx_fee": 1, "scheduled_date": nil, "client_ref": "",
		"created_at": now + 1, "updated_at": now + 1, // 比主交易晚，清單的順序才會固定
	}
	for k, v := range main {
		if _, ok := fee[k]; !ok {
			fee[k] = v
		}
	}
	e.wantRow(*got.FeeID, fee)

	pair := e.pair(transfer(ref("b")))
	out := map[string]any{"id": pair.Out.ID, "type": "transfer_out", "account_id": "bank", "transfer_to_account_id": "cash",
		"category_id": "", "note": "轉帳", "exclude_from_stats": 0, "linked_id": pair.In.ID, "client_ref": ref("b")}
	in := map[string]any{"id": pair.In.ID, "type": "transfer_in", "account_id": "cash", "transfer_to_account_id": "bank",
		"category_id": "", "note": "轉帳", "exclude_from_stats": 0, "linked_id": pair.Out.ID, "client_ref": ""}
	for k, v := range main {
		for _, want := range []map[string]any{out, in} {
			if _, ok := want[k]; !ok {
				want[k] = v
			}
		}
	}
	e.wantRow(pair.Out.ID, out)
	e.wantRow(pair.In.ID, in)
}

func TestInsertIncomeHasNoFee(t *testing.T) {
	e := setup(t)
	in := expense("")
	in.Type, in.CategoryID, in.AccountID, in.AICreated = "income", "", "", false
	got := e.insert(in)
	if got.FeeID != nil || got.FXFee != 5 || e.count("user_id = 'u'") != 1 {
		t.Errorf("收入不應產生手續費交易：%+v", got)
	}
	e.wantRow(got.ID, map[string]any{"category_id": nil, "account_id": nil, "linked_id": "", "ai_created": 0})
}

func TestInsertFeeRounds(t *testing.T) {
	e := setup(t)
	for amount, want := range map[float64]int{2.5: 3, 2.4: 2, -4: 0} {
		var id string
		e.must(e.inTx(func(tx pgx.Tx) (err error) {
			id, err = transactions.InsertFee(t.Context(), tx, now, transactions.FeeInput{
				OwnerID: "u", MainID: "m", Amount: amount, Date: "2026-01-01", Note: "自訂", RecurringID: "r", ScheduledDate: "2026-01-02",
			})
			return err
		}))
		e.wantRow(id, map[string]any{"amount": want, "note": "自訂", "source_recurring_id": "r", "scheduled_date": "2026-01-02", "category_id": nil, "ai_created": 0})
	}
}

func TestDisabledCreditCard(t *testing.T) {
	e := setup(t)
	for id, want := range map[string]bool{"off": true, "old-off": true, "card": false, "bank": false, "none": false, "": false} {
		if got, err := transactions.DisabledCreditCard(t.Context(), e.s.Pool, "u", id); err != nil || got != want {
			t.Errorf("%q 得到 %v %v", id, got, err)
		}
	}
	if got, err := transactions.DisabledCreditCard(t.Context(), e.s.Pool, "other", "off"); err != nil || got {
		t.Error("別人的帳戶應當成不存在")
	}
	in := expense("")
	in.AccountID = "off"
	err := e.inTx(func(tx pgx.Tx) error {
		_, err := transactions.InsertIncomeExpense(t.Context(), tx, now, in)
		return err
	})
	if !errors.Is(err, transactions.ErrCardDisabled) || e.count("true") != 0 {
		t.Errorf("得到 %v", err)
	}
}

func TestResend(t *testing.T) {
	e := setup(t)
	first, second := e.insert(expense(ref("a"))), e.insert(expense(ref("a")))
	if second.Inserted || second.ID != first.ID || *second.FeeID != *first.FeeID || second.FXFee != 5 || second.TWD != 320 || second.UpdatedAt != now {
		t.Errorf("重送應拿到同一筆：%+v %+v", first, second)
	}
	theirs := expense(ref("a"))
	theirs.OwnerID, theirs.AccountID, theirs.CategoryID = "other", "", ""
	if got := e.insert(theirs); !got.Inserted {
		t.Error("別人用同一個識別碼不算重送")
	}
	if a, b := e.insert(expense("")), e.insert(expense("")); !b.Inserted || a.ID == b.ID {
		t.Error("沒有識別碼時每次都要新增")
	}

	made, again := e.pair(transfer(ref("b"))), e.pair(transfer(ref("b")))
	if made.Out.Amount != 10 || again.Out.Amount != 320 {
		t.Errorf("金額應和 Node 一樣，新增時是原幣、重送時是台幣：%v %v", made.Out.Amount, again.Out.Amount)
	}
	again.Out.Amount, again.In.Amount = 10, 10
	if made != again {
		t.Errorf("\n%+v\n%+v", made, again)
	}
	testdb.Exec(t, e.s, "DELETE FROM transactions WHERE id = $1", made.In.ID)
	want := transactions.TransferLeg{ToAccountID: "bank", Currency: "TWD", LinkedID: made.In.ID}
	if got := e.pair(transfer(ref("b"))); got.In != want || got.Out.ID != made.Out.ID || got.Out.ToAccountID != "" {
		t.Errorf("轉入那一筆不在時：%+v", got)
	}
}

// 不是識別碼重複的錯誤要照原樣回傳，兩筆都不留下。
func TestInsertFailureLeavesNothing(t *testing.T) {
	e := setup(t)
	testdb.Exec(t, e.s, `ALTER TABLE transactions ADD CONSTRAINT test_only CHECK (type <> 'transfer_in' AND is_fx_fee = 0)`)
	if err := e.inTx(func(tx pgx.Tx) error {
		_, err := transactions.InsertTransferPair(t.Context(), tx, now, transfer(ref("a")))
		return err
	}); err == nil {
		t.Error("轉帳應失敗")
	}
	if err := e.inTx(func(tx pgx.Tx) error {
		_, err := transactions.InsertIncomeExpense(t.Context(), tx, now, expense(""))
		return err
	}); err == nil {
		t.Error("支出應失敗")
	}
	if n := e.count("true"); n != 0 {
		t.Errorf("留下 %d 筆", n)
	}
}

func TestDeleteCascade(t *testing.T) {
	e := setup(t)
	keep, a := e.insert(expense("")), e.insert(expense(""))
	testdb.Exec(t, e.s, `INSERT INTO transaction_tag_links (transaction_id, tag_id, user_id, created_at) VALUES ($1, 'trip', 'u', 1)`, a.ID)
	remove := func(owner string, ids ...string) (out transactions.Deleted) {
		e.must(e.inTx(func(tx pgx.Tx) (err error) {
			out, err = transactions.DeleteCascade(t.Context(), tx, e.d, owner, ids)
			return err
		}))
		out.AfterCommit()
		return out
	}
	remove("other", a.ID, *a.FeeID)
	if e.count("true") != 4 {
		t.Error("不能刪除別人的交易")
	}
	if got := remove("u", a.ID, *a.FeeID, "", a.ID); len(got.IDs) != 2 {
		t.Errorf("%v", got.IDs)
	}
	if e.count("id = ANY($1)", []string{keep.ID, *keep.FeeID}) != 2 || e.count("true") != 2 {
		t.Error("應只刪除指定的兩筆")
	}
	if n := testdb.One[int](t, e.s, "SELECT count(*) FROM transaction_tag_links"); n != 0 {
		t.Error("標籤連結沒有刪除")
	}
	if got := remove("u", "", ""); len(got.IDs) != 0 || e.count("true") != 2 {
		t.Error("沒有 ID 時什麼都不該刪")
	}
}

func TestFindEditBlock(t *testing.T) {
	if transactions.FindEditBlock(nil) != nil || transactions.FindEditBlock(new(int64)) != nil {
		t.Error("一般交易可以修改")
	}
	if b := transactions.FindEditBlock(new(int64(1))); b == nil || b.Code != "FxFeeImmutable" || b.Status != 422 {
		t.Errorf("%+v", b)
	}
}

// 正式站的交易帳戶不可以是 NULL。新增時沒有帳戶、修改與批次修改時清除帳戶都要成功，手續費跟著清除。
func TestNoAccountInLegacyDatabase(t *testing.T) {
	e := prepare(t, testdb.NewLegacy(t, 5)).batch()
	none := map[string]any{"account_id": ""}
	made := e.create(`{"type":"income","amount":100,"date":"2026-01-02"}`)
	e.wantRow(made.ID, none)

	card := `{"type":"expense","accountId":"card","currency":"USD","amount":10,"fxRate":32,"fxFee":5,"date":"2026-01-02"}`
	one, many := e.create(card), e.create(card)
	if one.FeeID == nil || many.FeeID == nil {
		t.Fatal("沒有產生手續費")
	}
	e.put(one.ID, `{"type":"expense","accountId":"","currency":"USD","amount":10,"fxRate":32,"fxFee":5,"date":"2026-01-03"}`)
	e.wantRow(one.ID, map[string]any{"account_id": "", "date": "2026-01-03"})
	if n := e.count("linked_id = $1 AND is_fx_fee = 1 AND account_id <> ''", one.ID); n != 0 {
		t.Error("手續費還留在原本的帳戶")
	}
	for _, account := range []string{`""`, "null"} {
		if w := e.Do("u", "POST", path+"/batch-update", `{"ids":["`+many.ID+`"],"patch":{"accountId":`+account+`}}`); w.Code != 200 {
			t.Fatalf("%s 得到 %d %s", account, w.Code, w.Body)
		}
		e.wantRow(many.ID, none)
		e.wantRow(*many.FeeID, none)
	}
	if w := e.Do("u", "GET", path, ""); w.Code != 200 || strings.Contains(w.Body.String(), `"accountId":"card"`) {
		t.Errorf("清單得到 %d %s", w.Code, w.Body)
	}
}
