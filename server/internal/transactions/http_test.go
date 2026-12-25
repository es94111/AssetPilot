package transactions_test

import (
	"fmt"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const path = "/api/transactions"

func validation(message, field string) string {
	return fmt.Sprintf(`{"error":%q,"code":"ValidationError","field":%q}`, message, field)
}

func TestCreateRejects(t *testing.T) {
	e := setup(t)
	bad := func(body string, status int, want string) {
		t.Helper()
		e.Want("u", "POST", path, body, status, want)
	}
	bad(`{"date":"2026-13-01"}`, 400, `{"error":"日期格式無效"}`)
	bad(`{"type":"x"}`, 400, `{"error":"交易類型無效"}`)
	bad(`[1]`, 400, `{"error":"交易類型無效"}`)
	bad(`不是 JSON`, 400, `{"error":"交易類型無效"}`)
	bad(`{"type":"expense","categoryId":"their-cat"}`, 400, `{"error":"分類不存在或無權限"}`)
	bad(`{"type":"expense","categoryId":"food"}`, 400, `{"error":"交易必須指派至子分類，不能直接掛在父分類底下"}`)
	bad(`{"type":"expense","accountId":"theirs"}`, 400, `{"error":"帳戶不存在或無權限"}`)
	bad(`{"type":"expense","accountId":"off"}`, 409, `{"error":"此信用卡已停用，無法新增刷卡消費","code":"CreditCardDisabled"}`)
	for _, amount := range []string{"0", "-1", `"文字"`, "null", `""`} {
		bad(`{"type":"income","accountId":"off","amount":`+amount+`}`, 400, validation("金額必須大於 0", "amount"))
	}
	bad(`{"type":"income","amount":1,"currency":"USD","fxRate":0}`, 400, `{"error":"匯率必須為有限且大於 0 的數值"}`)
	bad(`{"type":"transfer_out","amount":1}`, 400, `{"error":"轉帳請用轉帳功能新增，才會同時記下轉出與轉入"}`)
	bad(`{"type":"expense","amount":1,"tagIds":["none"]}`, 400, `{"error":"標籤不存在或無權限","code":"TagNotFound"}`)
	if w := e.Do("u", "POST", path, `{"type":"expense","amount":1,"tagIds":["stopped"]}`); w.Code != 409 || !strings.Contains(w.Body.String(), `"TagDisabled"`) {
		t.Errorf("%d %s", w.Code, w.Body)
	}
	e.Want("", "POST", path, `{}`, 401, `{"error":"未登入"}`)
	if n := e.count("true"); n != 0 {
		t.Errorf("被拒絕的請求寫入了 %d 筆", n)
	}
}

func TestCreate(t *testing.T) {
	e := setup(t)
	// 12.34 × 32.125 = 396.42，手續費用取整前的金額計算：5.95 → 6
	got := e.create(`{"type":"expense","accountId":"card","categoryId":"lunch","currency":"usd","amount":"12.34","fxRate":"32.125","date":"2026/7/5","tagIds":["trip"," trip ","gift"],"note":"午餐"}`)
	if got.TWDAmount != 396 || got.FXFee != 6 || got.FeeID == nil {
		t.Errorf("%+v", got)
	}
	e.wantRow(got.ID, map[string]any{"date": "2026-07-05", "currency": "USD", "original_amount": 12.34, "fx_rate": "32.125", "twd_amount": 396})
	if n := testdb.One[int](t, e.s, "SELECT count(*) FROM transaction_tag_links WHERE transaction_id = $1", got.ID); n != 2 {
		t.Errorf("有 %d 個標籤", n)
	}

	today := e.create(`{"type":"income","amount":999,"originalAmount":1.5,"date":"  "}`) // 台北已經是 12 點
	e.wantRow(today.ID, map[string]any{"date": "2026-12-23", "amount": 2, "original_amount": 1.5, "currency": "TWD", "note": ""})

	// 和 Node 一樣，標籤超過上限時交易照樣建立，只是沒有標籤。
	var ids []string
	for i := range 21 {
		id := fmt.Sprintf("tag%02d", i)
		ids = append(ids, `"`+id+`"`)
		testdb.Exec(t, e.s, `INSERT INTO transaction_tags (id, user_id, name, name_key, color, is_active, created_at, updated_at) VALUES ($1, 'u', $1, $1, '#112233', 1, 1, 1)`, id)
	}
	many := e.create(`{"type":"expense","amount":1,"tagIds":[` + strings.Join(ids, ",") + `]}`)
	if n := testdb.One[int](t, e.s, "SELECT count(*) FROM transaction_tag_links WHERE transaction_id = $1", many.ID); !many.Inserted || n != 0 {
		t.Errorf("%+v 有 %d 個標籤", many, n)
	}
}

// 回應遺失後重送，帳戶就算已經停用、標籤已經刪除也要回報成功。
func TestCreateResend(t *testing.T) {
	e := setup(t)
	body := `{"type":"expense","amount":5,"accountId":"card","fxFee":2,"date":"2026-01-01","clientRef":"` + ref("a") + `"}`
	first := e.create(body)
	testdb.Exec(t, e.s, "UPDATE accounts SET is_active = 0")
	e.Want("u", "POST", path, body, 201, fmt.Sprintf(`{"id":%q,"twdAmount":5,"fxFee":2,"feeId":%q,"updatedAt":%d,"inserted":false}`, first.ID, *first.FeeID, first.UpdatedAt))
	bad := strings.ToUpper(ref("a"))
	a, b := e.create(`{"type":"income","amount":1,"clientRef":"`+bad+`"}`), e.create(`{"type":"income","amount":1,"clientRef":"`+bad+`"}`)
	if !b.Inserted || a.ID == b.ID {
		t.Error("格式不對的識別碼應忽略")
	}
}

func TestDetail(t *testing.T) {
	e := setup(t)
	id := e.create(`{"type":"expense","accountId":"bank","amount":100,"date":"2026-01-02","tagIds":["trip"]}`).ID
	testdb.Exec(t, e.s, "UPDATE transactions SET created_at = 7, updated_at = 8, currency = NULL, note = NULL WHERE id = $1", id)
	want := func(recurring, name string) {
		t.Helper()
		e.Want("u", "GET", path+"/"+id, "", 200, fmt.Sprintf(`{"id":%q,"accountId":"bank","toAccountId":null,"type":"expense","amount":100,
			"currency":"TWD","originalAmount":100,"fxRate":"1","fxFee":0,"twdAmount":100,"date":"2026-01-02","categoryId":null,"note":"",
			"excludeFromStats":false,"isFxFee":false,"linkedId":"","sourceRecurringId":%s,"sourceRecurringName":%s,"scheduledDate":null,
			"createdAt":7,"updatedAt":8,"tags":[{"id":"trip","name":"trip","color":"#112233","isActive":true}],"attachments":[]}`, id, recurring, name))
	}
	want("null", "null")
	testdb.Exec(t, e.s, "UPDATE transactions SET source_recurring_id = 'r' WHERE id = $1", id)
	want(`"r"`, "null")
	testdb.Exec(t, e.s, "INSERT INTO recurring (id, user_id, type, amount, frequency, start_date, note) VALUES ('r', 'u', 'expense', 1, 'monthly', '2026-01-01', '')")
	want(`"r"`, `"（未命名配方）"`)
	testdb.Exec(t, e.s, "UPDATE recurring SET note = '房租'")
	want(`"r"`, `"房租"`)
	e.Want("other", "GET", path+"/"+id, "", 404, `{"error":"NotFound"}`)
}

func TestUpdateRejects(t *testing.T) {
	e := setup(t)
	tx := e.create(`{"type":"expense","amount":10,"accountId":"card","fxFee":3,"date":"2026-01-01"}`)
	move := testapi.Read[struct{ TransferOut struct{ ID string } }](t, e.Do("u", "POST", path+"/transfer", `{"fromId":"bank","toId":"cash","amount":5}`), 201).TransferOut.ID
	bad := func(id, body string, status int, want string) {
		t.Helper()
		e.Want("u", "PUT", path+"/"+id, body, status, want)
		e.Want("u", "PATCH", path+"/"+id, body, status, want)
	}
	bad("none", `{}`, 404, `{"error":"資源不存在或無權限","code":"NotFound"}`)
	bad(*tx.FeeID, `{}`, 422, `{"error":"此為自動產生的國外刷卡手續費交易，請改編輯對應的國外交易（修改後手續費會自動同步）","code":"FxFeeImmutable"}`)
	bad(tx.ID, `{"expectedUpdatedAt":"x"}`, 400, `{"error":"請帶 expected_updated_at","code":"MissingExpectedUpdatedAt"}`)
	bad(tx.ID, `{"expected_updated_at":1}`, 409, fmt.Sprintf(`{"error":"此筆已被其他裝置修改，請重新整理後再操作","code":"OptimisticLockConflict","serverUpdatedAt":%d}`, tx.UpdatedAt))
	bad(move, `{"type":"expense"}`, 422, `{"error":"轉帳交易僅能整對刪除，無法逐筆變更類型（請改用刪除後重建）","code":"TransferImmutable"}`)
	bad(tx.ID, `{"categoryId":1}`, 400, validation("categoryId 格式無效", "categoryId"))
	bad(tx.ID, `{"accountId":[]}`, 400, validation("accountId 格式無效", "accountId"))
	bad(tx.ID, `{"note":false}`, 400, validation("note 格式無效", "note"))
	bad(tx.ID, `{}`, 400, validation("日期格式無效", "date"))
	bad(tx.ID, `{"date":"2026-01-01"}`, 400, validation("交易類型無效", "type"))
	with := func(rest string) string { return `{"date":"2026-01-01","type":"expense",` + rest + `}` }
	bad(tx.ID, with(`"categoryId":"none"`), 400, validation("分類不存在或無權限", "categoryId"))
	bad(tx.ID, with(`"categoryId":"food"`), 400, validation("交易必須指派至子分類，不能直接掛在父分類底下", "categoryId"))
	bad(tx.ID, with(`"accountId":"theirs"`), 400, validation("帳戶不存在或無權限", "accountId"))
	bad(tx.ID, with(`"accountId":"off"`), 409, `{"error":"此信用卡已停用，無法新增刷卡消費","code":"CreditCardDisabled"}`)
	bad(tx.ID, with(`"amount":0`), 400, validation("金額必須大於 0", "amount"))
	bad(tx.ID, with(`"amount":1,"currency":"USD","fxRate":-1`), 400, `{"error":"匯率必須為有限且大於 0 的數值","code":"ValidationError"}`)
	bad(tx.ID, with(`"amount":1,"tagIds":["none"]`), 400, `{"error":"標籤不存在或無權限","code":"TagNotFound"}`)
	bad(tx.ID, `{"date":"2026-01-01","type":"transfer_in","amount":1}`, 422, `{"error":"收入與支出不能直接改成轉帳，請刪除後改用轉帳功能新增","code":"TransferImmutable"}`)
	bad(move, `{"date":"2026-01-01","type":"transfer_out","accountId":"bank","amount":1,"tagIds":["trip"]}`, 422, `{"error":"標籤僅支援收入與支出交易","code":"TagUnsupportedType"}`)
	bad(move, `{"date":"2026-01-01","type":"transfer_out","amount":1}`, 400, validation("轉帳的兩筆都要有帳戶，請選擇帳戶", "accountId"))
	many := `"` + strings.Join(strings.Split("abcdefghijklmnopqrstu", ""), `","`) + `"`
	bad(tx.ID, with(`"amount":1,"tagIds":[`+many+`]`), 400, `{"error":"每筆交易最多 20 個標籤","code":"TagLimitExceeded"}`)
	e.wantRow(tx.ID, map[string]any{"amount": 10, "updated_at": int(tx.UpdatedAt)})
}

// 沒有送手續費、金額與帳戶也沒改時，自己填的手續費要留著。舊版 App 讀不到手續費，改備註時不會帶上它。
func TestUpdateKeepsFeeWhenNotSent(t *testing.T) {
	e := setup(t)
	const money = `"type":"expense","accountId":"card","currency":"USD","amount":10,"fxRate":32`
	fee := func(id string) any {
		row := e.row(id)
		linked, _ := row["linked_id"].(string)
		if linked == "" {
			return nil
		}
		return e.row(linked)["amount"]
	}
	custom := e.create(`{` + money + `,"fxFee":88,"date":"2026-11-16"}`)
	if got := e.put(custom.ID, `{`+money+`,"date":"2026-11-17","categoryId":"lunch","note":"改備註"}`); got.FXFee != 88 {
		t.Errorf("改備註後手續費是 %v", got.FXFee)
	}
	e.wantRow(*custom.FeeID, map[string]any{"amount": 88, "date": "2026-11-17", "category_id": "lunch", "linked_id": custom.ID})

	free := e.create(`{` + money + `,"fxFee":0,"date":"2026-11-16"}`)
	if got := e.put(free.ID, `{`+money+`,"date":"2026-11-16","note":"不收手續費"}`); got.FXFee != 0 || fee(free.ID) != nil {
		t.Errorf("自己填 0 的手續費變成 %v", got.FXFee)
	}

	// 金額、匯率、帳戶或類型改了，或明確要求重新計算，就照帳戶的費率算。
	auto := e.create(`{` + money + `,"date":"2026-11-16"}`).FXFee
	if auto <= 0 || auto == 88 {
		t.Fatalf("自動計算的手續費是 %v", auto)
	}
	for _, body := range []string{
		`{` + money + `,"fxFee":null,"date":"2026-11-16"}`,
		`{` + money + `,"fxFee":"","date":"2026-11-16"}`,
	} {
		e.put(custom.ID, `{`+money+`,"fxFee":88,"date":"2026-11-16"}`)
		if got := e.put(custom.ID, body); got.FXFee != auto {
			t.Errorf("%s 得到 %v，應重新計算成 %v", body, got.FXFee, auto)
		}
	}
	for _, body := range []string{
		`{"type":"expense","accountId":"card","currency":"USD","amount":20,"fxRate":32,"date":"2026-11-16"}`,
		`{"type":"expense","accountId":"card","currency":"USD","amount":10,"fxRate":64,"date":"2026-11-16"}`,
	} {
		e.put(custom.ID, `{`+money+`,"fxFee":88,"date":"2026-11-16"}`)
		if got := e.put(custom.ID, body); got.FXFee == 88 || got.FXFee == 0 {
			t.Errorf("%s 得到 %v，應重新計算", body, got.FXFee)
		}
	}
	e.put(custom.ID, `{`+money+`,"fxFee":88,"date":"2026-11-16"}`)
	if got := e.put(custom.ID, `{"type":"expense","accountId":"cash","currency":"USD","amount":10,"fxRate":32,"date":"2026-11-16"}`); got.FXFee != 0 {
		t.Errorf("換到沒有手續費的帳戶後是 %v", got.FXFee)
	}
}

// 手續費交易要跟著原交易修改、消失、再出現。
func TestUpdateKeepsFeeInSync(t *testing.T) {
	e := setup(t)
	tx := e.create(`{"type":"expense","accountId":"card","currency":"USD","amount":12.34,"fxRate":32.125,"date":"2026-11-16"}`)
	fee := *tx.FeeID
	if got := e.put(tx.ID, `{"type":"expense","accountId":"card","categoryId":"lunch","currency":"USD","amount":0.29,"fxRate":50,"fxFee":3,"date":"2026-11-17","excludeFromStats":true}`); got.FXFee != 3 || got.UpdatedAt <= tx.UpdatedAt {
		t.Errorf("%+v", got)
	}
	e.wantRow(tx.ID, map[string]any{"amount": 15, "linked_id": fee, "exclude_from_stats": 1, "category_id": "lunch"})
	e.wantRow(fee, map[string]any{"amount": 3, "original_amount": 3, "twd_amount": 3, "date": "2026-11-17", "category_id": "lunch", "exclude_from_stats": 1, "linked_id": tx.ID})
	e.put(tx.ID, `{"type":"expense","accountId":"card","currency":"USD","amount":1,"fxRate":50,"fxFee":0,"date":"2026-11-17"}`)
	e.wantRow(tx.ID, map[string]any{"linked_id": "", "category_id": nil})
	if e.row(fee) != nil {
		t.Error("手續費改成 0 後應刪除")
	}
	if got := e.put(tx.ID, `{"type":"expense","accountId":"card","currency":"USD","amount":1.67,"fxRate":20,"date":"2026-11-16"}`); got.FXFee != 1 {
		t.Errorf("%+v", got)
	}
	linked := e.row(tx.ID)["linked_id"].(string)
	e.wantRow(linked, map[string]any{"amount": 1, "is_fx_fee": 1, "linked_id": tx.ID})
	e.put(tx.ID, `{"type":"income","amount":9,"date":"2026-11-16"}`)
	if e.row(linked) != nil || e.count("true") != 1 {
		t.Error("改成收入後不應留下手續費")
	}
}

func TestUpdateTagsAndNoteFlags(t *testing.T) {
	e := setup(t)
	id := e.create(`{"type":"expense","amount":10,"date":"2026-01-01","note":"AI 寫的","tagIds":["trip"]}`).ID
	testdb.Exec(t, e.s, "UPDATE transactions SET ai_created = 1, note_ai_modified = 1, pre_ai_note = '原本', updated_at = 9999999999999 WHERE id = $1", id)
	testdb.Exec(t, e.s, "UPDATE transaction_tags SET is_active = 0 WHERE id = 'trip'")
	links := func() string {
		return testdb.One[string](t, e.s, "SELECT COALESCE(string_agg(tag_id, ',' ORDER BY tag_id), '') FROM transaction_tag_links")
	}
	if got := e.put(id, `{"type":"expense","amount":11,"date":"2026-01-01","note":"AI 寫的"}`); got.UpdatedAt != 10_000_000_000_000 {
		t.Errorf("版本必須比原本大，得到 %d", got.UpdatedAt)
	}
	e.wantRow(id, map[string]any{"note_ai_modified": 1, "pre_ai_note": "原本", "ai_created": 1})
	if links() != "trip" {
		t.Error("沒有送 tagIds 時標籤不變")
	}
	e.put(id, `{"type":"expense","amount":11,"date":"2026-01-01","note":"我改的","tagIds":["gift","trip"]}`)
	e.wantRow(id, map[string]any{"note_ai_modified": 0, "pre_ai_note": "", "ai_created": 1})
	if links() != "gift,trip" {
		t.Error("原本就有的停用標籤可以保留")
	}
	e.put(id, `{"type":"expense","amount":11,"date":"2026-01-01","tagIds":["gift"]}`)
	if w := e.Do("u", "PUT", path+"/"+id, `{"type":"expense","amount":12,"date":"2026-01-01","tagIds":["trip"]}`); w.Code != 409 || links() != "gift" {
		t.Errorf("重新加上停用的標籤應拒絕：%d %s", w.Code, links())
	}
	e.wantRow(id, map[string]any{"amount": 11})
}

func TestDelete(t *testing.T) {
	e := setup(t)
	tx := e.create(`{"type":"expense","amount":10,"accountId":"card","fxFee":3}`)
	e.Want("other", "DELETE", path+"/"+tx.ID, "", 404, `{"error":"NotFound"}`)
	e.Want("u", "DELETE", path+"/"+tx.ID, `{"expectedUpdatedAt":0}`, 400, `{"error":"請帶 expected_updated_at","code":"MissingExpectedUpdatedAt"}`)
	e.Want("u", "DELETE", path+"/"+tx.ID, fmt.Sprintf(`{"expected_updated_at":"%d"}`, tx.UpdatedAt), 200, `{"ok":true}`)
	if n := e.count("true"); n != 0 {
		t.Errorf("手續費應一起刪除，剩 %d 筆", n)
	}
	other := e.create(`{"type":"expense","amount":10,"accountId":"card","fxFee":3}`)
	e.Want("u", "DELETE", path+"/"+*other.FeeID, "", 200, `{"ok":true}`)
	if n := e.count("true"); n != 0 {
		t.Errorf("從手續費刪除時原交易也一起刪除，剩 %d 筆", n)
	}
}

func TestTransfer(t *testing.T) {
	e := setup(t)
	for _, route := range []string{path + "/transfer", "/api/transfers"} {
		bad := func(body string, status int, want string) {
			t.Helper()
			e.Want("u", "POST", route, body, status, want)
		}
		bad(`{"fromId":"bank"}`, 400, `{"error":"缺少帳戶資訊"}`)
		bad(`{"fromId":"bank","toAccountId":"bank"}`, 400, `{"error":"轉出與轉入帳戶不可相同"}`)
		bad(`{"fromId":"bank","toId":"none"}`, 400, `{"error":"金額必須大於 0"}`)
		bad(`{"fromId":"bank","toId":"theirs","amount":1}`, 404, `{"error":"NotFound"}`)
		bad(`{"fromId":"bank","toId":"usd","amount":1,"date":"x"}`, 422, `{"error":"CrossCurrencyTransfer","message":"跨幣別請分開記一筆支出 + 一筆收入"}`)
		bad(`{"fromId":"bank","toId":"cash","amount":1,"date":"x"}`, 400, validation("日期格式無效", "date"))
	}
	if e.count("true") != 0 {
		t.Fatal("被拒絕的轉帳寫入了資料")
	}
	type legs struct {
		TransferOut, TransferIn struct {
			ID, AccountID, ToAccountID, Currency, Date, LinkedID string
			Amount                                               float64
		}
		OK bool
	}
	body := `{"fromAccountId":"bank","toAccountId":"cash","amount":"81","clientRef":"` + ref("c") + `"}`
	first := testapi.Read[legs](t, e.Do("u", "POST", path+"/transfer", body), 201)
	second := testapi.Read[legs](t, e.Do("u", "POST", "/api/transfers", body), 201)
	if first != second || !first.OK || first.TransferOut.LinkedID != first.TransferIn.ID || first.TransferIn.AccountID != "cash" || first.TransferOut.Date != "2026-12-23" {
		t.Errorf("\n%+v\n%+v", first, second)
	}
	e.wantRow(first.TransferIn.ID, map[string]any{"note": "轉帳", "amount": 81, "client_ref": ""})
	// 修改其中一筆之後仍然連著，刪除時才會兩筆一起刪。
	if w := e.Do("u", "PUT", path+"/"+first.TransferOut.ID, `{"type":"transfer_out","amount":81,"date":"2026-12-22","accountId":"bank","note":"改過"}`); w.Code != 200 {
		t.Fatal(w.Code, w.Body)
	}
	e.wantRow(first.TransferOut.ID, map[string]any{"note": "改過", "linked_id": first.TransferIn.ID})
	e.Want("u", "DELETE", path+"/"+first.TransferIn.ID, "", 200, `{"ok":true}`)
	if e.count("true") != 0 {
		t.Error("轉帳兩筆應一起刪除")
	}
}
