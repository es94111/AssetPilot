package recurring_test

import (
	"encoding/json/v2"
	"fmt"
	"slices"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/golden"
	"github.com/es94111/AssetPilot/server/internal/recurring"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func TestOriginalAmount(t *testing.T) {
	for _, c := range golden.Load[struct {
		TWD      float64  `json:"twd"`
		Currency string   `json:"currency"`
		Rate     string   `json:"rate"`
		Out      *float64 `json:"out"`
	}](t, "recurring-original") {
		got, err := recurring.OriginalAmount(c.TWD, c.Currency, c.Rate)
		if c.Out == nil {
			if err == nil {
				t.Errorf("%v %s %q 應該失敗，得到 %v", c.TWD, c.Currency, c.Rate, got)
			}
		} else if err != nil || got != *c.Out {
			t.Errorf("%v %s %q：得到 %v %v，應為 %v", c.TWD, c.Currency, c.Rate, got, err, *c.Out)
		}
	}
}

// 時點與結果和 server/testdata/parity/recurring.mjs 用 Node 路由驗證的相同。
// 伺服器停機半年要補記，使用者自己暫停半年則不補記。
func TestCatchUpAfterHalfYear(t *testing.T) { // REC-02
	t.Parallel()
	st := start(t, testdb.New(t), "")
	st.person("rec02", pacific)
	st.rule("rec02", "r", "monthly", "2025-10-30", "")
	st.set("2025-10-30T12:00:00Z")
	st.rule("rec02", "paused", "monthly", "2025-10-30", "")
	st.process("rec02", "2")
	st.want("rec02", "PATCH", "/api/recurring/paused/toggle", "", 200, `{"isActive":false}`)
	st.set("2026-05-01T06:59:59.999Z")
	st.process("rec02", "6")
	st.want("rec02", "PATCH", "/api/recurring/paused/toggle", "", 200, `{"isActive":true}`)
	st.process("rec02", "1")
	st.wantDates("paused", "2025-10-30", "2026-04-30")
	st.process("rec02", "0")
	st.wantDates("r", "2025-10-30", "2025-11-30", "2025-12-30", "2026-01-30", "2026-02-28", "2026-03-30", "2026-04-30")
	if got := st.state("r"); got != "2026-04-30/0" {
		t.Error(got)
	}
}

func TestMissingPlacesNeedAttention(t *testing.T) { // REC-03
	t.Parallel()
	st := start(t, testdb.New(t), "")
	st.person("u", "Asia/Taipei")
	st.person("other", "Asia/Taipei")
	for _, c := range []struct {
		id, extra string
		start     string
		flagged   bool
	}{
		{"account", "account_id = 'gone'", "2026-12-23", true},
		{"category", "category_id = 'gone'", "2026-12-23", true},
		{"not-due", "category_id = 'gone'", "2030-01-01", true}, // 還沒到期也會標記
		{"foreign-account", "account_id = 'other-cash'", "2026-12-23", true},
		{"foreign-category", "category_id = 'other-food'", "2026-12-23", true},
		{"card-off", "account_id = 'u-off'", "2026-12-23", true},
		{"income-card-off", "account_id = 'u-off', type = 'income'", "2026-12-23", false},
		{"fine", "account_id = 'u-card', category_id = 'u-food'", "2026-12-23", false},
		{"blank", "account_id = '', category_id = ''", "2026-12-23", false},
	} {
		st.rule("u", c.id, "monthly", c.start, c.extra)
	}
	st.process("u", "3")
	st.process("u", "0")
	for id, flagged := range map[string]bool{
		"account": true, "category": true, "not-due": true, "foreign-account": true, "foreign-category": true,
		"card-off": true, "income-card-off": false, "fine": false, "blank": false,
	} {
		want, dates := "2026-12-23/0", []string{"2026-12-23"}
		if flagged {
			want, dates = "/1", nil
		}
		if got := st.state(id); got != want {
			t.Errorf("%s 是 %s，應為 %s", id, got, want)
		}
		st.wantDates(id, dates...)
	}
	if st.log() != "" {
		t.Error(st.log())
	}
	// 修改後取消標記，繼續入帳。
	st.want("u", "PUT", "/api/recurring/account", `{"frequency":"monthly","startDate":"2026-12-23","amount":70,"accountId":"u-cash"}`, 200, `{"ok":true}`)
	st.process("u", "1")
	st.wantDates("account", "2026-12-23")
}

// 以使用者時區的日期為準，包含夏令時間切換當天的午夜。
func TestMidnightInUserZone(t *testing.T) { // REC-04
	t.Parallel()
	st := start(t, testdb.New(t), "")
	for i, c := range []struct{ zone, start, before, midnight string }{
		{pacific, "2026-05-01", "2026-05-01T06:59:59.999Z", "2026-05-01T07:00:00Z"},
		{pacific, "2027-01-01", "2027-01-01T07:59:59.999Z", "2027-01-01T08:00:00Z"},
		{pacific, "2026-03-08", "2026-03-08T07:59:59.999Z", "2026-03-08T08:00:00Z"}, // 當天凌晨跳快一小時
		{pacific, "2026-03-09", "2026-03-09T06:59:59.999Z", "2026-03-09T07:00:00Z"},
		{pacific, "2026-11-02", "2026-11-02T07:59:59.999Z", "2026-11-02T08:00:00Z"}, // 前一天撥慢一小時
		{"Asia/Taipei", "2026-05-01", "2026-04-30T15:59:59.999Z", "2026-04-30T16:00:00Z"},
		{"", "2026-05-01", "2026-04-30T15:59:59.999Z", "2026-04-30T16:00:00Z"}, // 沒設定時用台北
	} {
		id := fmt.Sprint("u", i)
		st.person(id, c.zone)
		st.rule(id, id, "daily", c.start, "")
		st.set(c.before)
		st.process(id, "0")
		st.wantDates(id)
		st.set(c.midnight)
		st.process(id, "1")
		st.process(id, "0")
		st.wantDates(id, c.start)
	}
}

func TestMonthEnds(t *testing.T) { // REC-01
	t.Parallel()
	st := start(t, testdb.New(t), "")
	st.person("u", "Asia/Taipei")
	st.set("2028-03-31T00:00:00Z")
	st.rule("u", "31", "monthly", "2027-12-31", "")
	st.rule("u", "leap", "yearly", "2024-02-29", "")
	st.rule("u", "weekly", "weekly", "2028-02-23", "")
	st.process("u", "15")
	st.wantDates("31", "2027-12-31", "2028-01-31", "2028-02-29", "2028-03-31")
	st.wantDates("leap", "2024-02-29", "2025-02-28", "2026-02-28", "2027-02-28", "2028-02-29")
	st.wantDates("weekly", "2028-02-23", "2028-03-01", "2028-03-08", "2028-03-15", "2028-03-22", "2028-03-29")
}

// 每一欄都要和 Node 寫入的相同，手續費另存一筆並互相連結。
func TestPostedRows(t *testing.T) {
	t.Parallel()
	st := start(t, testdb.New(t), "")
	st.person("u", "Asia/Taipei")
	st.rule("u", "usd", "monthly", "2026-12-23", `amount = 1000, currency = 'usd', fx_rate = '32.5', fx_fee = 14.5, note = '訂閱',
		category_id = 'u-food', account_id = 'u-card', exclude_from_stats = 1`)
	st.rule("u", "old", "monthly", "2026-12-23", "type = 'income', currency = NULL, fx_rate = NULL, fx_fee = 9, note = NULL, account_id = ''")
	st.process("u", "2")
	row := func(where string) map[string]any {
		t.Helper()
		var out map[string]any
		if err := json.Unmarshal([]byte(testdb.One[string](t, st.s, "SELECT to_jsonb(t)::text FROM transactions t WHERE "+where)), &out); err != nil {
			t.Fatal(err)
		}
		return out
	}
	main, fee, old := row("source_recurring_id = 'usd' AND is_fx_fee = 0"), row("is_fx_fee = 1"), row("source_recurring_id = 'old'")
	now := float64(st.now().UnixMilli())
	base := map[string]any{
		"user_id": "u", "type": "expense", "date": "2026-12-23", "scheduled_date": "2026-12-23", "source_recurring_id": "usd",
		"category_id": "u-food", "account_id": "u-card", "transfer_to_account_id": "", "tags": "[]", "fx_fee": 0.0,
		"exclude_from_stats": 1.0, "repayment_summary_id": "", "ai_created": 0.0, "note_ai_modified": 0.0, "pre_ai_note": "",
		"client_ref": "", "created_at": now, "updated_at": now,
	}
	if testdb.Legacy() { // 只有舊結構才有這一欄，程式沒有用到
		base["to_account_id"] = nil
	}
	for _, c := range []struct {
		name string
		got  map[string]any
		want map[string]any
	}{
		{"外幣", main, map[string]any{"id": main["id"], "linked_id": fee["id"], "is_fx_fee": 0.0, "amount": 1000.0, "twd_amount": 1000.0,
			"original_amount": 30.77, "currency": "USD", "fx_rate": "32.5", "note": "訂閱 (自動)"}},
		{"手續費", fee, map[string]any{"id": fee["id"], "linked_id": main["id"], "is_fx_fee": 1.0, "amount": 15.0, "twd_amount": 15.0,
			"original_amount": 15.0, "currency": "TWD", "fx_rate": "1", "note": "訂閱 國外刷卡手續費 (自動)",
			"created_at": now + 1, "updated_at": now + 1}}, // 見 TestPostingTimes
		{"收入", old, map[string]any{"id": old["id"], "linked_id": "", "is_fx_fee": 0.0, "amount": 70.0, "twd_amount": 70.0, "type": "income",
			"original_amount": 70.0, "currency": "TWD", "fx_rate": "1", "note": " (自動)", "category_id": nil, "account_id": nil,
			"source_recurring_id": "old", "exclude_from_stats": 0.0}},
	} {
		for k, v := range base {
			if _, ok := c.want[k]; !ok {
				c.want[k] = v
			}
		}
		if len(c.got) != len(c.want) {
			t.Errorf("%s有 %d 欄，應為 %d 欄", c.name, len(c.got), len(c.want))
		}
		for k, v := range c.got {
			if v != c.want[k] {
				t.Errorf("%s的 %s 是 %#v，應為 %#v", c.name, k, v, c.want[k])
			}
		}
	}
}

// 清單依建立時間排序。Go 常在一毫秒內寫完，時間沒有前進時，手續費仍要排在主交易之後。
// 主交易不能晚於規則的更新時間，否則使用者馬上改起始日時，會被當成 Node 寫到一半而漏記。
func TestPostingTimes(t *testing.T) {
	t.Parallel()
	st := start(t, testdb.New(t), "")
	st.person("u", "Asia/Taipei")
	st.rule("u", "a", "daily", "2026-12-21", "fx_fee = 3")
	st.rule("u", "b", "daily", "2026-12-21", "fx_fee = 3")
	st.process("u", "6") // 測試的時鐘固定不動
	if n := testdb.One[int](t, st.s, `SELECT count(*) FROM transactions m JOIN transactions f ON f.id = m.linked_id AND f.linked_id = m.id
		JOIN recurring r ON r.id = m.source_recurring_id
		WHERE m.is_fx_fee = 0 AND f.is_fx_fee = 1 AND f.created_at = m.created_at + 1 AND m.created_at <= r.updated_at`); n != 6 {
		t.Errorf("只有 %d 筆的時間正確", n)
	}
	for _, id := range []string{"a", "b"} {
		st.want("u", "PUT", "/api/recurring/"+id, `{"type":"expense","amount":70,"frequency":"daily","startDate":"2026-12-22"}`, 200, `{"ok":true}`)
	}
	st.process("u", "0")
	st.set("2026-12-24T04:00:00Z")
	st.process("u", "2")
}

// 舊資料庫沒有檢查條件。不能入帳的那一筆略過並留下紀錄，其餘照常，兩種帳本都一樣。
func TestBadRuleDoesNotStopOthers(t *testing.T) {
	t.Parallel()
	st := start(t, testdb.New(t), "recurring")
	for _, name := range []string{"recurring_amount_check", "recurring_frequency_check"} {
		st.exec("ALTER TABLE recurring DROP CONSTRAINT IF EXISTS " + name)
	}
	for _, name := range []string{"transactions_amount_check", "transactions_original_amount_check"} {
		st.exec("ALTER TABLE transactions DROP CONSTRAINT IF EXISTS " + name)
	}
	st.family("L", "data", "Asia/Taipei")
	bad := map[string]string{
		"a-rate": "currency = 'USD', fx_rate = 'abc'", "b-zero": "currency = 'USD', fx_rate = '0'",
		"c-minus": "currency = 'USD', fx_rate = '-1'", "d-nan": "amount = 'NaN'", "e-amount": "amount = -5",
		"f-write": "note = '寫入時失敗'",
	}
	st.exec("ALTER TABLE transactions ADD CONSTRAINT no_note CHECK (note NOT LIKE '寫入時失敗%')")
	for _, owner := range []string{"owner", "data"} {
		for id, extra := range bad {
			st.rule(owner, owner+id, "monthly", "2026-12-23", extra)
		}
		st.rule(owner, owner+"none", "monthly", "2026-12-23", "start_date = NULL")
		st.rule(owner, owner+"weird", "never", "2026-12-22", "")
		st.rule(owner, owner+"z", "monthly", "2026-12-23", "")
	}
	for _, target := range []string{"/api/recurring", "/api/recurring?ledgerId=L"} {
		if w := st.send("owner", "GET", target, ""); w.Code != 200 {
			t.Fatalf("自動補記失敗不能影響原本的請求：%d %s", w.Code, w.Body)
		}
	}
	for _, owner := range []string{"owner", "data"} {
		if got := st.column("SELECT source_recurring_id FROM transactions WHERE user_id = $1 ORDER BY 1", owner); !slices.Equal(got, []string{owner + "weird", owner + "z"}) {
			t.Errorf("%s 入帳了 %v", owner, got)
		}
		for id := range bad {
			if got := st.state(owner + id); got != "/0" || !strings.Contains(st.log(), "recurringId="+owner+id) {
				t.Errorf("%s 應保持原狀並留下紀錄：%s", owner+id, got)
			}
		}
	}
}

// 個人帳本超過 30 筆時，其餘交給背景。同一筆固定收支累積的期數一次補完。
func TestLongBacklogContinuesInBackground(t *testing.T) {
	t.Parallel()
	st := start(t, testdb.New(t), "recurring")
	st.person("u", "Asia/Taipei")
	st.rule("u", "a", "daily", "2026-11-04", "") // 50 期
	st.rule("u", "b", "daily", "2026-12-04", "") // 20 期
	st.rule("u", "c", "monthly", "2026-12-23", "")
	block, err := st.s.Pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	if _, err := block.Exec(t.Context(), "SELECT 1 FROM recurring WHERE id = 'b' FOR UPDATE"); err != nil {
		t.Fatal(err)
	}
	if w := st.send("u", "GET", "/api/recurring", ""); w.Code != 200 { // 不等 b 就回應
		t.Fatalf("%d %s", w.Code, w.Body)
	}
	if a, rest := len(st.dates("a")), len(st.dates("b"))+len(st.dates("c")); a != 50 || rest != 0 {
		t.Errorf("回應時有 %d 與 %d 筆", a, rest)
	}
	if err := block.Commit(t.Context()); err != nil {
		t.Fatal(err)
	}
	st.d.Tasks.Wait()
	if b, c := len(st.dates("b")), len(st.dates("c")); b != 20 || c != 1 {
		t.Errorf("背景補了 %d 與 %d 筆", b, c)
	}
}

// 正式站的交易帳戶不可以是 NULL。沒有指定帳戶的固定收支照常補登，手續費也一樣，再處理一次不能重複。
func TestPostWithoutAccountInLegacyDatabase(t *testing.T) {
	t.Parallel()
	st := start(t, testdb.NewLegacy(t, 5), "")
	st.person("u", "Asia/Taipei")
	st.want("u", "POST", "/api/recurring/process", "", 200, `{"generated":0}`)
	id := created(t, st.send("u", "POST", api, `{"type":"income","amount":280,"frequency":"daily","startDate":"2026-12-22"}`))
	st.rule("u", "empty", "monthly", "2026-12-23", "account_id = ''")
	st.rule("u", "null", "monthly", "2026-12-23", "account_id = NULL, fx_fee = 3")
	st.process("u", "4")
	st.process("u", "0")
	st.wantDates(id, "2026-12-22", "2026-12-23")
	got := st.column("SELECT concat_ws('|', source_recurring_id, is_fx_fee, account_id, amount) FROM transactions WHERE source_recurring_id <> $1 ORDER BY 1", id)
	if want := []string{"empty|0||70", "null|0||70", "null|1||3"}; !slices.Equal(got, want) {
		t.Errorf("得到 %v，應為 %v", got, want)
	}
	if st.log() != "" {
		t.Error(st.log())
	}
}
