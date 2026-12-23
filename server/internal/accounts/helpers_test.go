package accounts

import (
	"encoding/json/v2"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ledger"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/tasks"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// signedIn 用 Cookie 的內容當作登入者，讓測試走完整的權限入口。
type signedIn struct{}

func (signedIn) Authenticate(r *http.Request) (auth.Identity, error) {
	c, err := r.Cookie(auth.CookieName)
	if err != nil {
		return auth.Identity{}, httpapi.Reject(http.StatusUnauthorized, "請先登入")
	}
	return auth.Identity{OwnerID: c.Value, ActorID: c.Value, Timezone: "Asia/Taipei", Email: c.Value + "@example.test"}, nil
}

func (signedIn) CheckAdmin(*http.Request, auth.Identity, bool) error { return nil }

// 測試的現在是台北 2026-08-15 12:00。
var testNow = time.Date(2026, 8, 15, 4, 0, 0, 0, time.UTC)

// site 是接上真正權限入口和路由的 API。
type site struct {
	t *testing.T
	s *store.Store
	h http.Handler
}

func siteOn(t *testing.T, s *store.Store) site {
	t.Helper()
	log, now := slog.New(slog.DiscardHandler), func() time.Time { return testNow }
	background := tasks.New(log)
	t.Cleanup(background.Wait)
	guard := &access.Guard{Auth: signedIn{}}
	guard.Ledgers = ledger.New(ledger.Options{Store: s, Now: now, Log: log, Tasks: background, Hooks: &guard.Hooks})
	rt := httpapi.NewRouter("accounts", http.NotFoundHandler())
	rt.Log = log
	Register(rt, &core.Deps{Store: s, Log: log, Now: now, Tasks: background, Access: guard})
	return site{t, s, rt}
}

// newSite 有兩位使用者 jia 和 yi，還沒有任何帳戶。
func newSite(t *testing.T) site {
	t.Helper()
	t.Parallel()
	s := testdb.New(t)
	testdb.User(t, s, "jia")
	testdb.User(t, s, "yi")
	return siteOn(t, s)
}

type object = map[string]any

func request(userID, method, path, body string) *http.Request {
	var content io.Reader
	if body != "" {
		content = strings.NewReader(body)
	}
	r := httptest.NewRequest(method, path, content)
	r.Header.Set("Cookie", auth.CookieName+"="+userID)
	return r
}

func (a site) send(r *http.Request) (int, any) {
	a.t.Helper()
	w := httptest.NewRecorder()
	a.h.ServeHTTP(w, r)
	var out any
	if err := json.Unmarshal(w.Body.Bytes(), &out); err != nil {
		a.t.Fatalf("%s %s 的回應不是 JSON：%d %s", r.Method, r.URL, w.Code, w.Body)
	}
	return w.Code, out
}

// call 以 jia 的身分送出請求。
func (a site) call(method, path, body string) (int, object) {
	a.t.Helper()
	status, out := a.send(request("jia", method, path, body))
	fields, _ := out.(object)
	return status, fields
}

// ok 送出請求並要求狀態碼是 want。
func (a site) ok(want int, method, path, body string) object {
	a.t.Helper()
	status, out := a.call(method, path, body)
	if status != want {
		a.t.Fatalf("%s %s %s 得到 %d %v，應為 %d", method, path, body, status, out, want)
	}
	return out
}

// want 比對整個回應內容，多或少一個欄位都算錯。
func (a site) want(status int, body, method, path, input string) {
	a.t.Helper()
	got := a.ok(status, method, path, input)
	same(a.t, method+" "+path+" "+input, got, body)
}

func same(t *testing.T, name string, got any, want string) {
	t.Helper()
	var expected any
	if err := json.Unmarshal([]byte(want), &expected); err != nil {
		t.Fatalf("%s 的預期內容不是 JSON：%v", name, err)
	}
	if !reflect.DeepEqual(got, expected) {
		t.Errorf("%s\n得到 %v\n應為 %v", name, got, expected)
	}
}

// account 新增一個帳戶，extra 是要另外設定的欄位，例如 "currency = 'USD'"。
func (a site) account(owner, id, accountType string, balance float64, created string, extra ...string) {
	a.t.Helper()
	testdb.Exec(a.t, a.s, `INSERT INTO accounts (id, user_id, name, category, account_type, currency, initial_balance, linked_bank_id, created_at, updated_at)
		VALUES ($1, $2, $1, $3, $4, 'TWD', $5, NULL, $6, 1000)`, id, owner, CategoryFromType(accountType), accountType, balance, created)
	if len(extra) > 0 {
		testdb.Exec(a.t, a.s, "UPDATE accounts SET "+strings.Join(extra, ", ")+" WHERE id = $1", id)
	}
}

// entry 新增一筆台幣交易。
func (a site) entry(owner, id, kind string, amount float64, date, accountID string, extra ...string) {
	a.t.Helper()
	testdb.Exec(a.t, a.s, `INSERT INTO transactions (id, user_id, type, amount, currency, original_amount, twd_amount, date, account_id, created_at, updated_at)
		VALUES ($1, $2, $3, $4, 'TWD', $4, $4, $5, $6, 1000, 1000)`, id, owner, kind, amount, date, accountID)
	if len(extra) > 0 {
		testdb.Exec(a.t, a.s, "UPDATE transactions SET "+strings.Join(extra, ", ")+" WHERE id = $1", id)
	}
}

// dayTrade 新增一筆現股當沖，讓帳戶不能刪除或改成其他類型。
func (a site) dayTrade(owner, id, accountID string) {
	a.t.Helper()
	testdb.Exec(a.t, a.s, "INSERT INTO stocks (id, user_id, symbol, name) VALUES ($1, $2, '2330', '台積電') ON CONFLICT DO NOTHING", owner+"-stock", owner)
	testdb.Exec(a.t, a.s, `INSERT INTO stock_transactions (id, user_id, stock_id, type, shares, price, date, day_trade, account_id)
		VALUES ($1, $2, $4, 'buy', 1000, 10, '2026-08-01', 1, $3)`, id, owner, accountID, owner+"-stock")
}

func (a site) count(sql string, args ...any) int {
	a.t.Helper()
	return testdb.One[int](a.t, a.s, "SELECT count(*) FROM "+sql, args...)
}

// sharedLedger 建立一本屬於 yi 的共用帳本 "shared"，資料擁有者是 "shared-data"，jia 的角色是 role。
func (a site) sharedLedger(role string) {
	a.t.Helper()
	testdb.Exec(a.t, a.s, `INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, timezone, is_shared, created_at)
		VALUES ('shared', '家庭', 'yi', 'shared-data', 'Asia/Taipei', 1, 1)`)
	testdb.Exec(a.t, a.s, "INSERT INTO ledger_members (ledger_id, user_id, role) VALUES ('shared', 'yi', 'owner'), ('shared', 'jia', $1)", role)
}
