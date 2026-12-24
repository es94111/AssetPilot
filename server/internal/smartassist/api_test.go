package smartassist_test

import (
	"context"
	"encoding/json/v2"
	"fmt"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ledger"
	"github.com/es94111/AssetPilot/server/internal/smartassist"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/tasks"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

var now = time.Date(2026, 12, 23, 4, 0, 0, 0, time.UTC)

// people 是登入檢查的替身，Cookie 的值就是使用者。帳本與權限用正式的程式。
type people struct{}

func (people) Authenticate(r *http.Request) (auth.Identity, error) {
	id := httpapi.CookieValue(r.Header, auth.CookieName)
	if id == "" {
		return auth.Identity{}, httpapi.Reject(http.StatusUnauthorized, "請先登入")
	}
	return auth.Identity{OwnerID: id, ActorID: id, Timezone: "Asia/Taipei", Email: id + "@example.test"}, nil
}

func (people) CheckAdmin(*http.Request, auth.Identity, bool) error { return nil }

func site(t *testing.T, s *store.Store) http.Handler {
	t.Helper()
	log := slog.New(slog.DiscardHandler)
	group := tasks.New(log)
	t.Cleanup(group.Wait)
	// 這四支 API 都不能順便執行固定收支。
	never := func(context.Context, string, string) { t.Error("觸發了自動工作") }
	neverShared := func(context.Context, string, string, access.LedgerActor) {
		t.Error("觸發了共用帳本的自動工作")
	}
	guard := &access.Guard{Auth: people{}, Hooks: access.Hooks{
		PersonalRecurring: never, PersonalStockRecurring: never, Maintenance: never,
		LedgerRecurring: neverShared, LedgerStockRecurring: neverShared,
	}}
	d := &core.Deps{Env: config.FromMap(nil), Store: s, Log: log, Now: func() time.Time { return now }, Tasks: group, Access: guard}
	d.Ledger = ledger.New(ledger.Options{Store: s, Env: d.Env, Now: d.Now, Log: log, Tasks: group, Hooks: &guard.Hooks})
	guard.Ledgers = d.Ledger
	rt := httpapi.NewRouter("all", http.NotFoundHandler())
	rt.Log = log
	smartassist.RegisterRecurring(rt, d)
	smartassist.RegisterTransactions(rt, d)
	smartassist.RegisterProfile(rt, d)
	return rt
}

func request(t testing.TB, method, target, user, body string) *http.Request {
	r := httptest.NewRequestWithContext(t.Context(), method, target, strings.NewReader(body))
	if user != "" {
		r.Header.Set("Cookie", auth.CookieName+"="+user)
	}
	return r
}

func call(t *testing.T, h http.Handler, method, target, user, body string, status int, want string) {
	t.Helper()
	w := httptest.NewRecorder()
	h.ServeHTTP(w, request(t, method, target, user, body))
	if w.Code != status || want != "" && w.Body.String() != want {
		t.Errorf("%s %s：得到 %d %s，應為 %d %s", method, target, w.Code, w.Body, status, want)
	}
}

func get[T any](t *testing.T, h http.Handler, target, user string) (enabled bool, suggestions []T) {
	t.Helper()
	w := httptest.NewRecorder()
	h.ServeHTTP(w, request(t, http.MethodGet, target, user, ""))
	var body struct {
		Enabled     bool `json:"enabled"`
		Suggestions []T  `json:"suggestions"`
	}
	if err := json.Unmarshal(w.Body.Bytes(), &body); err != nil || w.Code != http.StatusOK {
		t.Fatalf("%s：%d %s", target, w.Code, w.Body)
	}
	return body.Enabled, body.Suggestions
}

// family 建立 owner 與 viewer 共用的帳本 L，資料屬於 data。
func family(t *testing.T) *store.Store {
	t.Helper()
	s := testdb.New(t)
	for _, id := range []string{"owner", "viewer", "data", "other"} {
		testdb.User(t, s, id)
	}
	testdb.Exec(t, s, `INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, timezone, is_shared, created_at)
		VALUES ('L', '家用', 'owner', 'data', 'Asia/Taipei', 1, 1)`)
	testdb.Exec(t, s, `INSERT INTO ledger_members (ledger_id, user_id, role) VALUES ('L', 'owner', 'owner'), ('L', 'viewer', 'viewer')`)
	testdb.Exec(t, s, `INSERT INTO accounts (id, user_id, name) VALUES ('cash', 'data', '現金')`)
	testdb.Exec(t, s, `INSERT INTO categories (id, user_id, name, type, parent_id) VALUES
		('food', 'data', '餐飲', 'expense', ''), ('breakfast', 'data', '早餐', 'expense', 'food'), ('lunch', 'data', '午餐', 'expense', 'food'),
		('income', 'data', '收入', 'income', ''), ('bonus', 'data', '早餐', 'income', 'income'), ('rent', 'data', '房租', 'expense', 'food')`)
	return s
}

// pay 新增交易，extra 是其他欄位，例如 "is_fx_fee = 1"。
func pay(t *testing.T, s *store.Store, owner string, amount int, category, note, extra string, dates ...string) {
	t.Helper()
	for _, date := range dates {
		id := fmt.Sprint(owner, amount, category, note, extra, date)
		testdb.Exec(t, s, `INSERT INTO transactions (id, user_id, type, amount, twd_amount, date, category_id, account_id, note)
			VALUES ($1, $2, 'expense', $3::bigint, $3::bigint, $4, $5, 'cash', $6)`, id, owner, amount, date, category, note)
		if extra != "" {
			testdb.Exec(t, s, "UPDATE transactions SET "+extra+" WHERE id = $1", id)
		}
	}
}

var monthly = []string{"2026-09-10", "2026-10-10", "2026-11-10", "2026-12-10"}

const suggestions = "/api/recurring/suggestions?ledgerId=L"

func amounts(list []smartassist.RecurringSuggestion) []int {
	var out []int
	for _, s := range list {
		out = append(out, int(s.Amount))
	}
	return out
}

func TestRecurringSuggestions(t *testing.T) {
	s := family(t)
	h := site(t, s)
	pay(t, s, "data", 15000, "rent", "房租", "", monthly...)
	pay(t, s, "data", 3000, "gone", "", "twd_amount = 0", monthly...) // 舊資料沒有台幣金額，分類也已經刪除
	pay(t, s, "data", 100, "rent", "手續費", "is_fx_fee = 1", monthly...)
	pay(t, s, "data", 200, "rent", "不列入統計", "exclude_from_stats = 1", monthly...)
	pay(t, s, "data", 300, "rent", "轉帳", "type = 'transfer_out'", monthly...)
	pay(t, s, "data", 400, "rent", "還沒到", "", "2026-12-24", "2026-12-25", "2026-12-26")
	pay(t, s, "other", 500, "rent", "別人的", "", monthly...)

	w := httptest.NewRecorder()
	h.ServeHTTP(w, request(t, http.MethodGet, suggestions, "viewer", ""))
	want := `{"enabled":true,"suggestions":[` +
		`{"categoryId":"rent","categoryName":"房租","accountId":"cash","accountName":"現金","type":"expense","amount":15000,"suggestedAmount":15000,` +
		`"currency":"TWD","fxRate":"1","frequency":"monthly","confidence":0.97,"occurrences":4,"firstDate":"2026-09-10","lastDate":"2026-12-10",` +
		`"sampleNote":"房租","latestTransactionId":"data15000rent房租2026-12-10","suggestedStartDate":"2027-01-10",` +
		`"transactionIds":["data15000rent房租2026-09-10","data15000rent房租2026-10-10","data15000rent房租2026-11-10","data15000rent房租2026-12-10"],` +
		`"signature":"expense|rent|cash|TWD|15000"},` +
		`{"categoryId":"gone","categoryName":null,"accountId":"cash","accountName":"現金","type":"expense","amount":3000,"suggestedAmount":3000,` +
		`"currency":"TWD","fxRate":"1","frequency":"monthly","confidence":0.97,"occurrences":4,"firstDate":"2026-09-10","lastDate":"2026-12-10",` +
		`"sampleNote":"","latestTransactionId":"data3000gonetwd_amount = 02026-12-10","suggestedStartDate":"2027-01-10",` +
		`"transactionIds":["data3000gonetwd_amount = 02026-09-10","data3000gonetwd_amount = 02026-10-10","data3000gonetwd_amount = 02026-11-10","data3000gonetwd_amount = 02026-12-10"],` +
		`"signature":"expense|gone|cash|TWD|3000"}]}`
	if w.Code != 200 || w.Body.String() != want {
		t.Fatalf("得到 %d %s", w.Code, w.Body)
	}

	// 已經設定的不再提示，也不會佔用名額。
	for amount := range 7 {
		pay(t, s, "data", 20000+amount, "rent", "租金", "", monthly...)
	}
	testdb.Exec(t, s, `INSERT INTO recurring (id, user_id, type, amount, category_id, account_id, frequency, start_date)
		VALUES ('r', 'data', 'expense', 20006, 'rent', 'cash', 'monthly', '2026-09-10')`)
	for _, amount := range []string{"20005", "20005", "20004"} { // 重複忽略只留一筆
		call(t, h, http.MethodPost, "/api/recurring/suggestions/dismiss?ledgerId=L", "owner", `{"signature":" expense|rent|cash|TWD|`+amount+`\n"}`, 200, `{"dismissed":true}`)
	}
	if n := testdb.One[int](t, s, "SELECT count(*) FROM recurring_suggestion_dismissals WHERE user_id = 'data' AND dismissed_at = $1", now.UnixMilli()); n != 2 {
		t.Errorf("忽略清單有 %d 筆，應為 2 筆", n)
	}
	if _, list := get[smartassist.RecurringSuggestion](t, h, suggestions, "owner"); !slices.Equal(amounts(list), []int{20003, 20002, 20001, 20000, 15000}) {
		t.Errorf("得到 %v", amounts(list))
	}
	if n := testdb.One[int](t, s, "SELECT count(*) FROM recurring WHERE last_generated IS NULL"); n != 1 {
		t.Error("建議只能提示，不能改動固定收支")
	}
}

func TestSuggestionActive(t *testing.T) {
	s := family(t)
	h := site(t, s)
	pay(t, s, "data", 15000, "rent", "房租", "", monthly...)
	check := func(signature string, want bool) {
		t.Helper()
		id := auth.Identity{OwnerID: "data", ActorID: "owner", Timezone: "Asia/Taipei"}
		if got, err := smartassist.SuggestionActive(t.Context(), s.Pool, id, now, signature); err != nil || got != want {
			t.Errorf("%s：得到 %v %v，應為 %v", signature, got, err, want)
		}
	}
	check("expense|rent|cash|TWD|15000", true)
	check("expense|rent|cash|TWD|15001", false)
	call(t, h, http.MethodPut, "/api/user/settings/smart-assist", "owner", `{"enabled":false}`, 200, "")
	check("expense|rent|cash|TWD|15000", false)
}

func TestCategorySuggestions(t *testing.T) {
	s := family(t)
	h := site(t, s)
	pay(t, s, "data", 60, "breakfast", "早餐", "", "2026-12-01", "2026-12-02")
	pay(t, s, "data", 75, "breakfast", "早餐 蛋餅", "", "2026-12-03")
	pay(t, s, "data", 120, "lunch", "午餐便當", "", "2026-12-02")
	pay(t, s, "data", 90, "food", "早餐", "", "2026-12-02") // 上層分類不能使用
	pay(t, s, "data", 1, "lunch", "早餐", "is_fx_fee = 1", "2026-12-04")
	pay(t, s, "other", 90, "breakfast", "早餐", "", "2026-12-05")
	const target = "/api/transactions/suggestions?ledgerId=L&note="
	call(t, h, http.MethodGet, target+"%E6%97%A9%E9%A4%90", "viewer", "", 200,
		`{"enabled":true,"suggestions":[{"categoryId":"breakfast","categoryName":"早餐","parentName":"餐飲","confidence":0.86,"matchedCount":3}]}`)
	const none = `{"enabled":true,"suggestions":[]}`
	call(t, h, http.MethodGet, target+"%E6%97%A9%E9%A4%90&type=income", "viewer", "", 200, none)
	call(t, h, http.MethodGet, target+"+%E3%80%80", "viewer", "", 200, none)
	call(t, h, http.MethodGet, target+"zzz", "viewer", "", 200, none)
	call(t, h, http.MethodGet, "/api/transactions/suggestions?note=%E6%97%A9%E9%A4%90", "viewer", "", 200, none) // 自己的帳本沒有紀錄
	call(t, h, http.MethodGet, target+"x", "", "", 401, `{"error":"請先登入"}`)
}

func TestSetting(t *testing.T) {
	s := family(t)
	h := site(t, s)
	const target = "/api/user/settings/smart-assist"
	call(t, h, http.MethodGet, target, "owner", "", 200, `{"enabled":true}`)
	// 沒有設定列時建立，其他欄位和資料表的預設值相同。
	call(t, h, http.MethodPut, target, "owner", `{"enabled":false}`, 200, `{"enabled":false}`)
	testdb.Exec(t, s, `INSERT INTO user_settings (user_id, pinned_currencies, ai_assist_enabled, updated_at) VALUES ('other', '["TWD"]', 0, $1)`, now.UnixMilli())
	if n := testdb.One[int](t, s, `SELECT count(*) FROM user_settings a JOIN user_settings b ON b.user_id = 'other'
		WHERE a.user_id = 'owner' AND to_jsonb(a) - 'user_id' = to_jsonb(b) - 'user_id'`); n != 1 {
		t.Error("建立的設定和預設值不同")
	}
	// 關閉後只影響操作者自己。
	call(t, h, http.MethodGet, suggestions, "owner", "", 200, `{"enabled":false,"suggestions":[]}`)
	call(t, h, http.MethodGet, "/api/transactions/suggestions?ledgerId=L&note=x", "owner", "", 200, `{"enabled":false,"suggestions":[]}`)
	call(t, h, http.MethodGet, suggestions, "viewer", "", 200, `{"enabled":true,"suggestions":[]}`)
	// 已有設定時只改開關與時間。
	testdb.Exec(t, s, `UPDATE user_settings SET pinned_currencies = '["USD"]', language = 'en', push_dividend = 0, updated_at = 1 WHERE user_id = 'owner'`)
	call(t, h, http.MethodPut, target, "owner", `{"enabled":true}`, 200, `{"enabled":true}`)
	if n := testdb.One[int](t, s, `SELECT count(*) FROM user_settings WHERE user_id = 'owner' AND ai_assist_enabled = 1
		AND pinned_currencies = '["USD"]' AND language = 'en' AND push_dividend = 0 AND updated_at = $1`, now.UnixMilli()); n != 1 {
		t.Error("改開關時動到了其他設定")
	}
	for _, body := range []string{`{"enabled":"yes"}`, `{"enabled":1}`, `{"enabled":null}`, `{}`, `[true]`, `null`, `{bad`, ``} {
		call(t, h, http.MethodPut, target, "owner", body, 400, `{"error":"ValidationError","field":"enabled","message":"enabled 必須為布林值"}`)
	}
	call(t, h, http.MethodPut, target, "", `{"enabled":true}`, 401, "")
}

func TestDismissValidation(t *testing.T) {
	s := family(t)
	h := site(t, s)
	const target = "/api/recurring/suggestions/dismiss?ledgerId=L"
	const invalid = `{"error":"ValidationError","field":"signature","message":"signature 格式無效"}`
	for _, body := range []string{`{"signature":""}`, `{"signature":" \n"}`, `{"signature":0}`, `{"signature":null}`, `{}`, `[]`, `{bad`,
		`{"signature":"` + strings.Repeat("a", 401) + `"}`, `{"signature":"` + strings.Repeat("🌕", 200) + `a"}`} {
		call(t, h, http.MethodPost, target, "owner", body, 400, invalid)
	}
	for _, body := range []string{`{"signature":"` + strings.Repeat("🌕", 200) + `"}`, `{"signature":123}`} {
		call(t, h, http.MethodPost, target, "owner", body, 200, `{"dismissed":true}`)
	}
	call(t, h, http.MethodPost, target, "viewer", `{"signature":"a"}`, 403, `{"error":"此帳本為唯讀，無法修改資料"}`)
	call(t, h, http.MethodPost, target, "", `{"signature":"a"}`, 401, "")
	if n := testdb.One[int](t, s, "SELECT count(*) FROM recurring_suggestion_dismissals WHERE signature IN ('123', repeat('🌕', 200))"); n != 2 {
		t.Errorf("存了 %d 筆", n)
	}
	got := testdb.One[string](t, s, "SELECT string_agg(result || n, ' ' ORDER BY result) FROM (SELECT result, count(*) n FROM ledger_audit_log GROUP BY result) r")
	if got != "denied_read_only1 failed9 success2" {
		t.Errorf("帳本稽核是 %s", got)
	}
}

// 兩個寫入都是一句 upsert，沒有先讀再寫的空檔，所以沒有不上鎖的對照組。
func TestConcurrentWrites(t *testing.T) {
	s := testdb.NewSize(t, testdb.Workers)
	testdb.User(t, s, "u")
	h := site(t, s)
	testdb.SlowWrites(t, s, "user_settings", "recurring_suggestion_dismissals")
	testdb.Warm(t, s, testdb.Workers)
	for _, c := range []struct{ method, target, body, table string }{
		{http.MethodPut, "/api/user/settings/smart-assist", `{"enabled":false}`, "user_settings"},
		{http.MethodPost, "/api/recurring/suggestions/dismiss", `{"signature":"a"}`, "recurring_suggestion_dismissals"},
	} {
		got := testdb.Statuses(testdb.Contend(t, s, h, func(int) *http.Request { return request(t, c.method, c.target, "u", c.body) }))
		if n := testdb.One[int](t, s, "SELECT count(*) FROM "+c.table); got[http.StatusOK] != testdb.Workers || n != 1 {
			t.Errorf("%s：回應 %v，存了 %d 筆", c.target, got, n)
		}
	}
}

// 升級後的資料庫少了部分檢查，其餘的檢查標為 NOT VALID，不會回頭檢查以前的資料，
// 所以可能留有 NaN 與無限大。Node 把它們當成 0。
func TestUpgradedDatabase(t *testing.T) {
	s := family(t)
	testdb.Exec(t, s, `ALTER TABLE transactions DROP CONSTRAINT IF EXISTS transactions_amount_check, DROP CONSTRAINT IF EXISTS transactions_original_amount_check,
		DROP CONSTRAINT IF EXISTS transactions_amount_nonnegative, DROP CONSTRAINT IF EXISTS transactions_original_amount_nonnegative, DROP CONSTRAINT IF EXISTS transactions_twd_amount_nonnegative`)
	testdb.Exec(t, s, `ALTER TABLE recurring DROP CONSTRAINT IF EXISTS recurring_amount_check`)
	pay(t, s, "data", 700, "rent", "", "twd_amount = 'NaN', original_amount = 'Infinity'", monthly...)
	pay(t, s, "data", 800, "rent", "", "amount = 'NaN', twd_amount = 'NaN'", monthly...)
	testdb.Exec(t, s, `INSERT INTO recurring (id, user_id, type, amount, category_id, account_id, frequency, start_date)
		VALUES ('r', 'data', 'expense', 'NaN', 'rent', 'cash', 'monthly', '')`)
	if _, list := get[smartassist.RecurringSuggestion](t, site(t, s), suggestions, "owner"); !slices.Equal(amounts(list), []int{700}) || list[0].SuggestedAmount != 700 {
		t.Errorf("得到 %+v", list)
	}
}
