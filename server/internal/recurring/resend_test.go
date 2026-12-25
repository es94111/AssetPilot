package recurring_test

import (
	"fmt"
	"net/http/httptest"
	"slices"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const refA = "0123456789abcdef0123456789abcdef"

// resend 送出一次新增，回傳那一筆的識別碼。at 是用戶端送出的時間，want 是 inserted/current。
func (st *station) resend(at int, body, want string) string {
	st.t.Helper()
	w := st.send("u", "POST", api, fmt.Sprintf(`{"clientRef":"%s","clientRefAt":%d,"type":"expense","frequency":"daily","startDate":"2026-12-22","note":"影音",%s}`, refA, at, body))
	inserted, current, _ := strings.Cut(want, "/")
	id := created(st.t, w)
	if got := fmt.Sprintf(`{"id":"%s","inserted":%s,"current":%s}`, id, inserted, current); w.Body.String() != got {
		st.t.Errorf("%s\n得到 %s\n應為 %s", body, w.Body, got)
	}
	return id
}

// booked 依日期列出入過的帳：日期、金額、備註，手續費也算。
func (st *station) booked(want ...string) {
	st.t.Helper()
	if got := st.column("SELECT concat_ws(' ', date, type, twd_amount, currency, original_amount, note) FROM transactions ORDER BY date, is_fx_fee, id"); !slices.Equal(got, want) {
		st.t.Errorf("帳上是 %q\n應為 %q", got, want)
	}
}

func newStation(t *testing.T) *station {
	t.Parallel()
	st := start(t, testdb.New(t), "")
	st.person("u", "Asia/Taipei") // 今天是 2026-12-23
	return st
}

// 上次其實存好了、也入帳了。換過內容再送一次，規則和入過的帳都要是新的內容，不能各記一次。
func TestResendReplacesPosted(t *testing.T) {
	st := newStation(t)
	id := st.resend(1, `"amount":100`, "true/true")
	st.process("u", "2")
	st.booked("2026-12-22 expense 100 TWD 100 影音 (自動)", "2026-12-23 expense 100 TWD 100 影音 (自動)")

	st.resend(2, `"amount":100`, "false/true") // 一樣的內容什麼都不動
	version := testdb.One[int64](t, st.s, "SELECT updated_at FROM recurring")
	st.resend(3, `"amount":10,"currency":"USD","fxRate":30,"accountId":"u-card","categoryId":"u-food"`, "false/true")
	st.booked("2026-12-22 expense 300 USD 10 影音 (自動)", "2026-12-22 expense 5 TWD 5 影音 國外刷卡手續費 (自動)",
		"2026-12-23 expense 300 USD 10 影音 (自動)", "2026-12-23 expense 5 TWD 5 影音 國外刷卡手續費 (自動)")
	if got := testdb.One[int64](t, st.s, "SELECT updated_at FROM recurring"); got <= version {
		t.Errorf("換過內容後版本是 %d，原本 %d", got, version)
	}
	// 手續費也一起收回。收入與支出、日子都可以換，因為等於重新新增。
	st.want("u", "POST", api, `{"clientRef":"`+refA+`","type":"income","frequency":"monthly","startDate":"2026-12-23","amount":500}`, 200, `{"id":"`+id+`","inserted":false,"current":true}`)
	st.booked("2026-12-23 income 500 TWD 500  (自動)")
	st.process("u", "0")
	if n := testdb.One[int](t, st.s, "SELECT count(*) FROM recurring"); n != 1 {
		t.Errorf("有 %d 筆固定收支", n)
	}
}

// 換成還沒到的日子，今天那一筆收回之後不會再入帳。輸入不對時什麼都不動。
func TestResendLaterDate(t *testing.T) {
	st := newStation(t)
	id := st.resend(1, `"amount":100`, "true/true")
	st.process("u", "2")
	st.want("u", "POST", api, `{"clientRef":"`+refA+`","type":"expense","frequency":"daily","startDate":"2026-12-22","amount":0}`, 400,
		`{"error":"金額必須為有限且大於 0 的數值","code":"ValidationError","field":"amount"}`)
	st.wantDates(id, "2026-12-22", "2026-12-23")
	st.want("u", "POST", api, `{"clientRef":"`+refA+`","type":"expense","frequency":"monthly","startDate":"2027-01-05","amount":100}`, 200, `{"id":"`+id+`","inserted":false,"current":true}`)
	st.booked()
	st.process("u", "0")
	st.set("2027-01-05T04:00:00Z")
	st.process("u", "1")
	st.wantDates(id, "2027-01-05")
}

// 第一次的內容比第二次晚到，不能蓋回舊的內容。
func TestLateFirstAttempt(t *testing.T) {
	st := newStation(t)
	id := st.resend(20, `"amount":200`, "true/true")
	st.process("u", "2")
	st.resend(10, `"amount":100`, "false/false")
	st.want("u", "PUT", api+"/"+id, `{"clientRef":"`+refA+`","clientRefAt":10,"type":"expense","frequency":"daily","startDate":"2026-12-22","amount":100}`, 409,
		fmt.Sprintf(`{"error":"此筆已被其他裝置修改，請重新整理後再操作","code":"OptimisticLockConflict","serverUpdatedAt":%d}`, testdb.One[int64](t, st.s, "SELECT updated_at FROM recurring")))
	st.booked("2026-12-22 expense 200 TWD 200 影音 (自動)", "2026-12-23 expense 200 TWD 200 影音 (自動)")
	for _, at := range []string{`"abc"`, "0", "1.5", "1e300"} {
		st.want("u", "POST", api, `{"clientRef":"`+refA+`","clientRefAt":`+at+`}`, 400, `{"error":"clientRefAt 須為毫秒的時間","code":"ValidationError","field":"clientRefAt"}`)
	}
	st.want("u", "POST", api, `{"clientRef":"ABC"}`, 400, `{"error":"clientRef 須為 32 個小寫十六進位字元","code":"ValidationError","field":"clientRef"}`)
}

// 使用者改過、綁了發票、附了照片、加了標籤的都留著，只換金額。他自己刪掉的那一期不能又冒出來。
func TestResendKeepsTouched(t *testing.T) {
	st := newStation(t)
	st.exec("INSERT INTO transaction_tags (id, user_id, name, name_key, created_at, updated_at) VALUES ('g', 'u', '旅行', '旅行', 1, 1)")
	st.want("u", "POST", api, "", 400, `{"error":"類型無效（需為 income 或 expense）","code":"ValidationError","field":"type"}`)
	body := func(amount, start string) string {
		return `{"clientRef":"` + refA + `","type":"expense","frequency":"daily","startDate":"` + start + `","accountId":"u-card","currency":"USD","fxRate":10,"note":"影音","amount":` + amount + `}`
	}
	id := created(t, st.send("u", "POST", api, body("100", "2026-12-17")))
	st.process("u", "7") // 17 到 23 日
	on := func(day, sql string) {
		t.Helper()
		st.exec(sql, testdb.One[string](t, st.s, "SELECT id FROM transactions WHERE date = $1 AND is_fx_fee = 0", "2026-12-"+day))
	}
	on("17", "UPDATE transactions SET note = '改過', updated_at = updated_at + 5 WHERE id = $1")
	on("18", "INSERT INTO transaction_attachments (id, user_id, transaction_id, storage, local_path, filename, mime_type, byte_size, created_at) SELECT 'p', 'u', linked_id, 'local', 'x', 'x.png', 'image/png', 1, 1 FROM transactions WHERE id = $1")
	on("19", "INSERT INTO transaction_tag_links (transaction_id, tag_id, user_id, created_at) VALUES ($1, 'g', 'u', 1)")
	on("20", "DELETE FROM transactions WHERE $1 IN (id, linked_id)")
	kept := st.column("SELECT id FROM transactions WHERE date <= '2026-12-20' ORDER BY id")
	st.want("u", "POST", api, body("200", "2026-12-17"), 200, `{"id":"`+id+`","inserted":false,"current":true}`)
	st.wantDates(id, "2026-12-17", "2026-12-18", "2026-12-19", "2026-12-21", "2026-12-22", "2026-12-23")
	if got := st.column("SELECT DISTINCT twd_amount || '/' || is_fx_fee FROM transactions ORDER BY 1"); !slices.Equal(got, []string{"2000/0", "30/1"}) {
		t.Errorf("金額與手續費是 %q", got)
	}
	if got := st.column("SELECT id FROM transactions WHERE date <= '2026-12-20' ORDER BY id"); !slices.Equal(got, kept) {
		t.Errorf("留著的是 %q，應為 %q", got, kept)
	}
	if got := testdb.One[string](t, st.s, "SELECT note FROM transactions WHERE date = '2026-12-17' AND is_fx_fee = 0"); got != "改過" {
		t.Errorf("備註變成 %q", got)
	}
	st.process("u", "0")
	// 日子換掉了：從留著的那一期之後接著入帳，同一期不會有兩筆。
	st.want("u", "POST", api, strings.Replace(body("300", "2026-12-10"), "daily", "weekly", 1), 200, `{"id":"`+id+`","inserted":false,"current":true}`)
	st.wantDates(id, "2026-12-17", "2026-12-18", "2026-12-19")
	// 換成收入時，留著的支出照使用者改過的樣子留著，之後的才是收入。
	st.want("u", "POST", api, strings.Replace(body("300", "2026-12-10"), "expense", "income", 1), 200, `{"id":"`+id+`","inserted":false,"current":true}`)
	got := st.column("SELECT substr(date, 9) || type || twd_amount FROM transactions WHERE is_fx_fee = 0 ORDER BY date")
	if want := []string{"17expense3000", "18expense3000", "19expense3000", "20income3000", "21income3000", "22income3000", "23income3000"}; !slices.Equal(got, want) {
		t.Errorf("帳上是 %q，應為 %q", got, want)
	}
}

// 綁了發票的消費不能收回，換了金額之後發票仍然綁著。
func TestResendKeepsInvoice(t *testing.T) {
	st := newStation(t)
	id := st.resend(1, `"amount":100`, "true/true")
	st.process("u", "2")
	bound := testdb.One[string](t, st.s, "SELECT id FROM transactions WHERE date = '2026-12-22'")
	st.exec(`INSERT INTO expense_invoices (id, user_id, invoice_number, issue_date, issued_at, period, seller_name, seller_id, invoice_total, transaction_id, bound_amount, allocation_method)
		VALUES ('i', 'u', 'AB00000001', '2026-12-22', '2026-12-22', '11512', '店', '1', 100, $1, 100, 'proportional')`, bound)
	st.resend(2, `"amount":200`, "false/true")
	st.booked("2026-12-22 expense 200 TWD 200 影音 (自動)", "2026-12-23 expense 200 TWD 200 影音 (自動)")
	if got := testdb.One[string](t, st.s, "SELECT COALESCE(transaction_id, '') FROM expense_invoices"); got != bound {
		t.Errorf("發票綁到 %q，應為 %q", got, bound)
	}
	st.wantDates(id, "2026-12-22", "2026-12-23")
}

// 之後被編輯、暫停過，或隔了一天的，都不再當成同一次新增，入過的帳和內容都不動。刪掉的再送就是重新新增。
func TestResendAfterEdit(t *testing.T) {
	st := newStation(t)
	id := ""
	unchanged := func(name string) {
		t.Helper()
		before := st.saved(id)
		st.resend(1<<50, `"amount":200`, "false/false")
		if got := st.saved(id); got != before {
			t.Errorf("%s之後重送改到內容：%s，原本 %s", name, got, before)
		}
		st.booked("2026-12-22 expense 100 TWD 100 影音 (自動)", "2026-12-23 expense 100 TWD 100 影音 (自動)")
		st.want("u", "DELETE", api+"/"+id, "", 200, `{"ok":true}`)
		st.exec("DELETE FROM transactions")
	}
	again := func() {
		t.Helper()
		id = st.resend(1, `"amount":100`, "true/true")
		st.process("u", "2")
	}
	again()
	st.want("u", "PUT", api+"/"+id, `{"frequency":"daily","startDate":"2026-12-22","amount":300}`, 200, `{"ok":true}`)
	unchanged("編輯")
	again()
	st.want("u", "PATCH", api+"/"+id+"/toggle", "", 200, `{"isActive":false}`)
	unchanged("暫停")
	again()
	st.set("2026-12-24T04:00:00Z")
	unchanged("隔了一天")
}

// 畫面先在清單裡找到上次存好的那一筆，用修改的方式換內容，入過的帳也要跟著換。舊的畫面只改規則。
func TestReplaceByPut(t *testing.T) {
	st := newStation(t)
	id := st.resend(1, `"amount":100`, "true/true")
	st.process("u", "2")
	put := func(extra string) {
		t.Helper()
		st.want("u", "PUT", api+"/"+id, `{`+extra+`"type":"expense","frequency":"daily","startDate":"2026-12-22","note":"影音","amount":200}`, 200, `{"ok":true}`)
	}
	put(`"clientRef":"` + refA + `","clientRefAt":2,`)
	st.booked("2026-12-22 expense 200 TWD 200 影音 (自動)", "2026-12-23 expense 200 TWD 200 影音 (自動)")
	st.resend(3, `"amount":100`, "false/true")
	put(`"clientRef":"ffffffffffffffffffffffffffffffff",`) // 別的識別碼就是一般的修改
	st.booked("2026-12-22 expense 100 TWD 100 影音 (自動)", "2026-12-23 expense 100 TWD 100 影音 (自動)")
	st.resend(4, `"amount":900`, "false/false")
}

// 同一個識別碼同時送出 20 次，內容各不相同：只有一筆，內容與入過的帳都是最後送出的那一次。
func TestSameRefTogether(t *testing.T) {
	for _, locks := range []bool{false, true} {
		t.Run(fmt.Sprintf("上鎖=%v", locks), func(t *testing.T) {
			s := crowd(t, locks)
			st := start(t, s, "")
			st.person("u", "Asia/Taipei")
			responses := make([]*httptest.ResponseRecorder, testdb.Workers)
			gated(t, s, "recurring", testdb.Workers, func(i int) {
				responses[i] = st.send("u", "POST", api, fmt.Sprintf(`{"clientRef":"%s","clientRefAt":%d,"type":"expense","frequency":"monthly","startDate":"2026-12-23","amount":%d}`, refA, i+1, i+1))
			})
			got, inserted := testdb.Statuses(responses), 0
			for _, w := range responses {
				if strings.Contains(w.Body.String(), `"inserted":true`) {
					inserted++
				}
			}
			if n := testdb.One[int](t, s, "SELECT count(*) FROM recurring"); n != 1 || inserted != 1 || locks != (got[200] == testdb.Workers) {
				t.Errorf("有 %d 筆、%d 次說是新增，回應 %v", n, inserted, got)
			}
			if !locks {
				return // 由主鍵擋下，其餘的會失敗
			}
			st.send("u", "POST", api+"/process", "")
			st.booked(fmt.Sprintf("2026-12-23 expense %[1]d TWD %[1]d  (自動)", testdb.Workers))
			if n := testdb.One[int](t, s, "SELECT amount::int FROM recurring"); n != testdb.Workers {
				t.Errorf("金額是 %d", n)
			}
		})
	}
}
