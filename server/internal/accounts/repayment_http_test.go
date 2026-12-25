package accounts

import (
	"encoding/json/v2"
	"fmt"
	"regexp"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const repayPath = "/api/accounts/credit-card-repayment"

// debts 是一個銀行帳戶和三張由它扣款的信用卡，欠款 6000、3000、1000。
func debts(a site) {
	a.account("jia", "bank", "銀行", 100_000, "2026-01-01", "name = '台銀活存'")
	for i, debt := range []float64{6000, 3000, 1000} {
		id := fmt.Sprintf("card%d", i+1)
		a.account("jia", id, "信用卡", 0, fmt.Sprintf("2026-0%d-01", i+2), "linked_bank_id = 'bank'")
		a.entry("jia", "debt"+id, "expense", debt, "2026-08-10", id)
	}
}

func allocated(t *testing.T, body object) []float64 {
	t.Helper()
	var out []float64
	for _, item := range body["allocations"].([]any) {
		out = append(out, item.(object)["amount"].(float64))
	}
	return out
}

// 對應 creditCardRepayment.test.ts 的 V1 到 V5 與舊格式的拒絕情境。
func TestRepaymentRejected(t *testing.T) {
	a := newSite(t)
	debts(a)
	a.account("jia", "lonely", "銀行", 0, "2026-01-01")
	a.account("yi", "other", "銀行", 0, "2026-01-01")
	invalidAmount := `{"error":"還款總金額須為大於 0 的整數","code":"InvalidTotalAmount"}`
	tooSmall := `{"error":"金額過小，至少需 3 才能讓每張卡都分配到","code":"TotalAmountTooSmall"}`
	noCards := `{"error":"此付款帳戶目前沒有可還款的信用卡","code":"NoPayableCards"}`
	for _, c := range []struct{ name, body, want string }{
		{"V1：缺 fromAccountId", `{"totalAmount":5000}`, `{"error":"缺少必要參數"}`},
		{"V1：付款帳戶不存在", `{"fromAccountId":"nope"}`, `{"error":"付款帳戶不存在"}`},
		{"V1：付款帳戶是別人的", `{"fromAccountId":"other","totalAmount":1}`, `{"error":"付款帳戶不存在"}`},
		{"V2：付款帳戶為信用卡", `{"fromAccountId":"card1"}`, `{"error":"付款帳戶不可為信用卡"}`},
		{"兩者皆無", `{"fromAccountId":"bank"}`, `{"error":"缺少必要參數"}`},
		{"總金額空白、沒有明細", `{"fromAccountId":"bank","totalAmount":" ","repayments":[]}`, `{"error":"缺少必要參數"}`},
		{"V3：totalAmount 非正整數", `{"fromAccountId":"bank","totalAmount":5.5}`, invalidAmount},
		{"V3：0", `{"fromAccountId":"bank","totalAmount":0}`, invalidAmount},
		{"V3：負數排在沒有卡片前面", `{"fromAccountId":"lonely","totalAmount":-5}`, invalidAmount},
		{"V3：看不懂", `{"fromAccountId":"bank","totalAmount":"abc"}`, invalidAmount},
		{"V3：無限大", `{"fromAccountId":"bank","totalAmount":"Infinity"}`, invalidAmount},
		{"V4：無關聯卡", `{"fromAccountId":"lonely","totalAmount":1}`, noCards},
		{"V5：totalAmount 小於納入張數", `{"fromAccountId":"bank","totalAmount":2}`, tooSmall},
		{"舊格式加總帶小數", `{"fromAccountId":"bank","repayments":[{"cardId":"card1","amount":1000.5},{"cardId":"card2","amount":4000}]}`, invalidAmount},
		{"舊格式加總後小於納入張數", `{"fromAccountId":"bank","repayments":[{"amount":1},{"amount":1}]}`, tooSmall},
		{"舊格式金額看不懂時當成 0", `{"fromAccountId":"bank","repayments":[{"amount":"x"},{}]}`, invalidAmount},
	} {
		t.Run(c.name, func(t *testing.T) {
			b := site{t, a.s, a.h}
			b.want(400, c.want, "POST", repayPath, c.body)
		})
	}
	if a.count("transactions") != 3 || a.count("credit_card_repayment_summaries") != 0 {
		t.Error("被拒絕的還款不能留下資料")
	}
}

// 等比例分配寫入：T=5000，欠款 6000、3000、1000 → 3000、1500、500。
func TestRepaymentWritten(t *testing.T) {
	a := newSite(t)
	debts(a)
	got := a.ok(200, "POST", repayPath, `{"fromAccountId":"bank","date":"2026/8/15","totalAmount":"5000"}`)
	summary := got["summaryId"].(string)
	delete(got, "summaryId")
	same(t, "還款結果", got, `{"ok":true,"date":"2026-08-15","fromAccountId":"bank","currency":"TWD","totalAmount":5000,"allocations":[
		{"cardId":"card1","cardName":"card1","cardCurrency":"TWD","amount":3000,"amountInCardCurrency":3000,"balanceAfter":-3000},
		{"cardId":"card2","cardName":"card2","cardCurrency":"TWD","amount":1500,"amountInCardCurrency":1500,"balanceAfter":-1500},
		{"cardId":"card3","cardName":"card3","cardCurrency":"TWD","amount":500,"amountInCardCurrency":500,"balanceAfter":-500}]}`)
	// 轉出和轉入互相指向對方，都帶同一個摘要 ID。
	if n := a.count(`transactions o JOIN transactions i ON i.id = o.linked_id AND o.id = i.linked_id
		WHERE o.type = 'transfer_out' AND i.type = 'transfer_in' AND o.account_id = 'bank' AND o.transfer_to_account_id = i.account_id
		  AND i.transfer_to_account_id = 'bank' AND o.repayment_summary_id = $1 AND i.repayment_summary_id = $1
		  AND o.amount = i.amount AND o.amount = o.twd_amount AND o.original_amount = o.amount`, summary); n != 3 {
		t.Errorf("有 %d 組配對正確，應為 3 組", n)
	}
	if got := testdb.One[string](t, a.s, `SELECT DISTINCT concat_ws('|', date, currency, fx_rate, fx_fee, category_id, note, tags, exclude_from_stats, source_recurring_id,
		scheduled_date, is_fx_fee, ai_created, note_ai_modified, pre_ai_note, client_ref, created_at, updated_at) FROM transactions WHERE repayment_summary_id = $1`, summary); got !=
		"2026-08-15|TWD|1|0||信用卡還款|[]|0|||0|0|0|||1786766400000|1786766400000" {
		t.Errorf("還款交易的其他欄位是 %s", got)
	}
	if got := testdb.One[string](t, a.s, "SELECT concat_ws('|', user_id, date, from_account_id, from_account_name, from_currency, total_amount, input_mode) FROM credit_card_repayment_summaries WHERE id = $1", summary); got !=
		"jia|2026-08-15|bank|台銀活存|TWD|5000|total" {
		t.Errorf("摘要是 %s", got)
	}
	var saved []object
	if err := json.Unmarshal([]byte(testdb.One[string](t, a.s, "SELECT allocations FROM credit_card_repayment_summaries")), &saved); err != nil {
		t.Fatal(err)
	}
	if len(saved) != 3 || saved[0]["debtAtWrite"] != 6000.0 || a.count("transactions WHERE id = $1 AND type = 'transfer_in' AND account_id = 'card1'", saved[0]["transferInId"]) != 1 {
		t.Errorf("摘要的明細是 %v", saved)
	}
}

func TestRepaymentInput(t *testing.T) {
	for _, c := range []struct {
		name, body, mode string
		want             [3]float64
	}{
		{"舊格式 repayments[] 加總後重算", `{"fromAccountId":"bank","date":"x","repayments":[{"cardId":"card1","amount":1000},{"cardId":"card2","amount":"4000"}]}`, "legacy_items", [3]float64{3000, 1500, 500}},
		{"舊格式的小數加起來是整數", `{"fromAccountId":"bank","repayments":[{"amount":0.1},{"amount":0.2},{"amount":4999.7}]}`, "legacy_items", [3]float64{3000, 1500, 500}},
		{"totalAmount 與 repayments 併存時以前者為準", `{"fromAccountId":"bank","totalAmount":10000,"repayments":[{"cardId":"card1","amount":1}]}`, "total", [3]float64{6000, 3000, 1000}},
	} {
		t.Run(c.name, func(t *testing.T) {
			a := newSite(t)
			debts(a)
			got := a.ok(200, "POST", repayPath, c.body)
			if amounts := allocated(t, got); [3]float64(amounts) != c.want || got["date"] != "2026-08-15" {
				t.Errorf("得到 %v", got)
			}
			if mode := testdb.One[string](t, a.s, "SELECT input_mode FROM credit_card_repayment_summaries"); mode != c.mode {
				t.Errorf("input_mode 是 %s，應為 %s", mode, c.mode)
			}
		})
	}
}

// 美元卡用台幣帳戶還款：欠 100.5 美元，匯率 30，換成 3015 台幣。
func TestRepaymentCurrency(t *testing.T) {
	a := newSite(t)
	a.account("jia", "bank", "銀行", 0, "2026-01-01")
	a.account("jia", "usd", "信用卡", -100.5, "2026-01-01", "linked_bank_id = 'bank'", "currency = 'USD'")
	testdb.Exec(t, a.s, "INSERT INTO exchange_rates (user_id, currency, rate_to_twd, updated_at) VALUES ('jia', 'USD', '30', 1)")
	got := a.ok(200, "GET", "/api/accounts/bank/repayment-cards", "")
	same(t, "欠款", got["cards"], `[{"id":"usd","name":"usd","currency":"USD","debt":3015,"debtInCardCurrency":100.5}]`)
	got = a.ok(200, "POST", repayPath, `{"fromAccountId":"bank","totalAmount":1000}`)
	same(t, "分配", got["allocations"], `[{"cardId":"usd","cardName":"usd","cardCurrency":"USD","amount":1000,"amountInCardCurrency":33.33,"balanceAfter":-67.17}]`)
	if got := testdb.One[string](t, a.s, "SELECT string_agg(concat_ws('|', type, currency, original_amount, fx_rate, amount), ' ' ORDER BY type) FROM transactions"); got !=
		"transfer_in|USD|33.33|30|999.9 transfer_out|TWD|1000|1|1000" {
		t.Errorf("寫入 %s", got)
	}
}

// 寫到一半失敗時全部還原，並回報還款專用的錯誤文字。
func TestRepaymentIsAtomic(t *testing.T) {
	a := newSite(t)
	debts(a)
	testdb.Exec(t, a.s, `CREATE FUNCTION fail_summary() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN RAISE EXCEPTION ''模擬寫入失敗''; END'`)
	testdb.Exec(t, a.s, "CREATE TRIGGER fail_summary BEFORE INSERT ON credit_card_repayment_summaries FOR EACH ROW EXECUTE FUNCTION fail_summary()")
	a.want(500, `{"error":"還款寫入失敗，本次全部未寫入"}`, "POST", repayPath, `{"fromAccountId":"bank","totalAmount":5000}`)
	if n := a.count("transactions"); n != 3 {
		t.Errorf("失敗後有 %d 筆交易，應維持 3 筆", n)
	}
}

// aiCreated 由 MCP 使用，寫入的每筆交易都要標記。
func TestRepaymentCreatedByAI(t *testing.T) {
	a := newSite(t)
	debts(a)
	err := a.s.InTx(t.Context(), func(tx pgx.Tx) error {
		if err := LockRepayment(t.Context(), tx, "jia"); err != nil {
			return err
		}
		cards, err := CollectPayableCards(t.Context(), tx, "jia", "bank", "TWD")
		if err != nil {
			return err
		}
		details, err := ComputeRepayment(t.Context(), tx, "jia", "TWD", 5000, cards)
		if err != nil {
			return err
		}
		_, err = ExecuteRepayment(t.Context(), tx, RepaymentOrder{
			OwnerID: "jia", FromAccountID: "bank", FromAccountName: "台銀活存", FromCurrency: "TWD", Date: "2026-08-15",
			Total: 5000, InputMode: InputTotal, Details: details, AICreated: true,
		}, 1)
		return err
	})
	if err != nil {
		t.Fatal(err)
	}
	if n := a.count("transactions WHERE ai_created = 1 AND repayment_summary_id <> ''"); n != 6 {
		t.Errorf("有 %d 筆標記為 AI 建立，應為 6 筆", n)
	}
}

func TestRepaymentSummary(t *testing.T) {
	a := newSite(t)
	debts(a)
	id := a.ok(200, "POST", repayPath, `{"fromAccountId":"bank","totalAmount":5000}`)["summaryId"].(string)
	path := "/api/credit-card-repayment-summaries/" + id
	// check 比對三張卡的狀態。
	check := func(name string, want ...string) {
		t.Helper()
		got := a.ok(200, "GET", path, "")
		stale := false
		for i, item := range got["allocations"].([]any) {
			if status := item.(object)["status"]; status != want[i] {
				t.Errorf("%s：第 %d 張卡是 %v，應為 %s", name, i+1, status, want[i])
			}
			stale = stale || want[i] != "intact"
		}
		if got["stale"] != stale {
			t.Errorf("%s：stale 是 %v", name, got["stale"])
		}
	}
	testdb.Exec(t, a.s, "UPDATE accounts SET name = '改名後的銀行', currency = 'USD' WHERE id = 'bank'")
	a.want(200, `{"id":"`+id+`","date":"2026-08-15","fromAccount":{"id":"bank","name":"台銀活存","currency":"TWD"},"totalAmount":5000,
		"inputMode":"total","createdAt":"2026-08-15T04:00:00.000Z","stale":false,"allocations":[
		{"cardId":"card1","cardName":"card1","cardCurrency":"TWD","amount":3000,"amountInCardCurrency":3000,"status":"intact"},
		{"cardId":"card2","cardName":"card2","cardCurrency":"TWD","amount":1500,"amountInCardCurrency":1500,"status":"intact"},
		{"cardId":"card3","cardName":"card3","cardCurrency":"TWD","amount":500,"amountInCardCurrency":500,"status":"intact"}]}`, "GET", path, "")
	set := func(change, where string) {
		t.Helper()
		testdb.Exec(t, a.s, "UPDATE transactions SET "+change+" WHERE repayment_summary_id = '"+id+"' AND "+where)
	}
	set("note = '改備註'", "true")
	check("只改備註", "intact", "intact", "intact")
	set("original_amount = original_amount + 0.004", "true")
	check("差距小於 0.005", "intact", "intact", "intact")
	set("original_amount = 9999", "type = 'transfer_out' AND transfer_to_account_id = 'card1'")
	set("date = '2026-08-16'", "type = 'transfer_in' AND account_id = 'card2'")
	check("改金額與改日期", "modified", "modified", "intact")
	testdb.Exec(t, a.s, "DELETE FROM transactions WHERE repayment_summary_id = $1 AND type = 'transfer_in' AND account_id = 'card3'", id)
	check("刪除一筆", "modified", "modified", "deleted")
	set("account_id = 'card3'", "type = 'transfer_in' AND account_id = 'card1'")
	check("改到別張卡", "modified", "modified", "deleted")

	testdb.Exec(t, a.s, "UPDATE credit_card_repayment_summaries SET allocations = '壞掉' WHERE id = $1", id)
	if got := a.ok(200, "GET", path, ""); got["stale"] != false || len(got["allocations"].([]any)) != 0 {
		t.Errorf("看不懂的明細得到 %v", got)
	}
	a.want(404, `{"error":"NotFound","code":"NotFound"}`, "GET", "/api/credit-card-repayment-summaries/nonexistent", "")
	if status, _ := a.send(request("yi", "GET", path, "")); status != 404 {
		t.Errorf("別人的摘要得到 %d", status)
	}
}

func TestRepaymentCards(t *testing.T) {
	a := newSite(t)
	debts(a)
	a.account("jia", "empty", "銀行", 100, "2026-01-01")
	a.account("jia", "cash", "現金", 100, "2026-01-01")
	a.account("jia", "unlinked", "信用卡", -5000, "2026-01-01", "linked_bank_id = ''")
	a.account("jia", "on-cash", "信用卡", -5000, "2026-01-01", "linked_bank_id = 'cash'")
	a.account("jia", "paid", "信用卡", 0, "2026-01-01", "linked_bank_id = 'bank'")
	a.account("jia", "tiny", "信用卡", -0.3, "2026-04-01", "linked_bank_id = 'bank'") // 同一天時依 ID 排序，未滿 1 元仍算 1 元
	got := a.ok(200, "GET", "/api/accounts/bank/repayment-cards", "")
	if at, _ := got["snapshotAt"].(string); !regexp.MustCompile(`^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$`).MatchString(at) {
		t.Errorf("snapshotAt 是 %q", at)
	}
	same(t, "有欠款的卡片", got, `{"fromAccount":{"id":"bank","name":"台銀活存","currency":"TWD"},"cards":[
		{"id":"card1","name":"card1","currency":"TWD","debt":6000,"debtInCardCurrency":6000},
		{"id":"card2","name":"card2","currency":"TWD","debt":3000,"debtInCardCurrency":3000},
		{"id":"card3","name":"card3","currency":"TWD","debt":1000,"debtInCardCurrency":1000},
		{"id":"tiny","name":"tiny","currency":"TWD","debt":1,"debtInCardCurrency":0.3}],"totalDebt":10001,"minTotalAmount":4,"snapshotAt":"2026-08-15T04:00:00.000Z"}`)
	for _, id := range []string{"empty", "cash"} { // 沒有關聯卡，以及付款帳戶不是銀行
		got := a.ok(200, "GET", "/api/accounts/"+id+"/repayment-cards", "")
		if len(got["cards"].([]any)) != 0 || got["totalDebt"] != 0.0 || got["minTotalAmount"] != 0.0 {
			t.Errorf("%s 得到 %v", id, got)
		}
	}
	a.want(400, `{"error":"付款帳戶不可為信用卡","code":"NotCreditCardPayer"}`, "GET", "/api/accounts/card1/repayment-cards", "")
	a.want(404, `{"error":"NotFound","code":"NotFound"}`, "GET", "/api/accounts/nonexistent/repayment-cards", "")
}

const (
	refA = "0123456789abcdef0123456789abcdef"
	refB = "0123456789abcdef0123456789abcdee"
)

func repayBody(ref string, total int) string {
	return fmt.Sprintf(`{"fromAccountId":"bank","date":"2026-08-14","totalAmount":%d,"clientRef":%q}`, total, ref)
}

// 送出後斷線再重送，要得到第一次的結果，不會多還一次。
func TestRepaymentReplay(t *testing.T) {
	a := newSite(t)
	debts(a)
	testdb.Exec(t, a.s, "UPDATE accounts SET initial_balance = -0.25 WHERE id = 'card1'") // 欠款有零頭，還款後餘額不能由摘要的整數推回來
	written := func(name string, repayments int) {
		t.Helper()
		if n, m := a.count("credit_card_repayment_summaries"), a.count("transactions WHERE type = 'transfer_in'"); n != repayments || m != 3*repayments {
			t.Errorf("%s：有 %d 次還款、%d 筆轉入", name, n, m)
		}
	}
	first := a.ok(200, "POST", repayPath, repayBody(refA, 10000))
	if first["inserted"] != true || first["summaryId"] == refA || first["date"] != "2026-08-14" {
		t.Fatalf("第一次得到 %v", first)
	}
	first["inserted"] = false
	want, _ := json.Marshal(first)
	// 已經還清，沒有 clientRef 的重送會被拒絕，有的要說清楚第一次成功了。
	for name, body := range map[string]string{
		"相同": repayBody(refA, 10000), "金額不同": repayBody(refA, 10), "金額看不懂": `{"fromAccountId":"bank","totalAmount":"x","clientRef":"` + refA + `"}`,
		"帳戶與日期不同": `{"fromAccountId":"card1","date":"2026-01-01","totalAmount":3,"clientRef":"` + refA + `"}`,
	} {
		a.want(200, string(want), "POST", repayPath, body)
		written(name, 1)
	}
	a.want(400, `{"error":"還款總金額須為大於 0 的整數","code":"InvalidTotalAmount"}`, "POST", repayPath, repayBody(refB, 0))
	// 第一次之後改過或刪掉那幾筆交易，重送仍不會再記一次。
	testdb.Exec(t, a.s, "UPDATE accounts SET name = '改名' WHERE id = 'card1'")
	testdb.Exec(t, a.s, "DELETE FROM transactions WHERE type LIKE 'transfer%'")
	a.want(200, string(want), "POST", repayPath, repayBody(refA, 10000))
	if n := a.count("transactions WHERE type LIKE 'transfer%'"); n != 0 {
		t.Errorf("刪除後重送又記了 %d 筆", n)
	}
	// 不同的 clientRef 是新的一次。
	second := a.ok(200, "POST", repayPath, repayBody(refB, 3000))
	if second["inserted"] != true || second["summaryId"] == first["summaryId"] || a.count("credit_card_repayment_summaries") != 2 {
		t.Errorf("換了 clientRef 得到 %v", second)
	}
	if status := a.ok(200, "GET", "/api/credit-card-repayment-summaries/"+second["summaryId"].(string), "")["stale"]; status != false {
		t.Error("帶 clientRef 的摘要應該能照常核對")
	}
}

// 第一次失敗時什麼都沒有寫入，同一個 clientRef 可以再送。沒有送時回應不變，格式不對時拒絕。
func TestRepaymentRefAfterFailure(t *testing.T) {
	a := newSite(t)
	debts(a)
	testdb.Exec(t, a.s, `CREATE FUNCTION fail_summary() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN RAISE EXCEPTION ''模擬寫入失敗''; END'`)
	testdb.Exec(t, a.s, "CREATE TRIGGER fail_summary BEFORE INSERT ON credit_card_repayment_summaries FOR EACH ROW EXECUTE FUNCTION fail_summary()")
	a.want(500, `{"error":"還款寫入失敗，本次全部未寫入"}`, "POST", repayPath, repayBody(refA, 5000))
	testdb.Exec(t, a.s, "DROP TRIGGER fail_summary ON credit_card_repayment_summaries")
	a.want(400, `{"error":"金額過小，至少需 3 才能讓每張卡都分配到","code":"TotalAmountTooSmall"}`, "POST", repayPath, repayBody(refA, 1))
	if got := a.ok(200, "POST", repayPath, repayBody(refA, 5000)); got["inserted"] != true || a.count("transactions") != 9 {
		t.Errorf("失敗後再送得到 %v", got)
	}
	for _, ref := range []string{`"abc"`, `"0123456789ABCDEF0123456789ABCDEF"`, `7`, `["` + refA + `"]`} {
		a.want(400, validation("clientRef", "clientRef 須為 32 個小寫十六進位字元"), "POST", repayPath, `{"fromAccountId":"bank","totalAmount":100,"clientRef":`+ref+`}`)
	}
	for _, ref := range []string{`null`, `""`} {
		got := a.ok(200, "POST", repayPath, `{"fromAccountId":"bank","totalAmount":100,"clientRef":`+ref+`}`)
		if _, ok := got["inserted"]; ok {
			t.Errorf("沒有送 clientRef 時不該有 inserted：%v", got)
		}
	}
	if n := a.count("credit_card_repayment_summaries WHERE allocations LIKE '%balanceAfter%'"); n != 1 {
		t.Errorf("有 %d 份摘要存了還款後餘額，沒有 clientRef 的要和以前相同", n)
	}
}

// 別人或別的帳本用了同一個 clientRef，各自記一次，看不到對方的結果。
func TestRepaymentRefIsPrivate(t *testing.T) {
	a := newSite(t)
	debts(a)
	a.sharedLedger("editor")
	for owner, prefix := range map[string]string{"yi": "y", "shared-data": "s"} {
		a.account(owner, prefix+"bank", "銀行", 0, "2026-01-01")
		a.account(owner, prefix+"card", "信用卡", -500, "2026-01-01", "linked_bank_id = '"+prefix+"bank'")
	}
	seen := map[any]bool{}
	for _, c := range []struct{ user, bank, ledger string }{{"jia", "bank", ""}, {"yi", "ybank", ""}, {"jia", "sbank", "shared"}} {
		r := request(c.user, "POST", repayPath, `{"fromAccountId":"`+c.bank+`","totalAmount":400,"clientRef":"`+refA+`"}`)
		if c.ledger != "" {
			r.Header.Set("X-Ledger-Id", c.ledger)
		}
		status, out := a.send(r)
		got, _ := out.(object)
		if status != 200 || got["inserted"] != true || got["fromAccountId"] != c.bank || seen[got["summaryId"]] {
			t.Errorf("%+v 得到 %d %v", c, status, got)
		}
		seen[got["summaryId"]] = true
	}
}
