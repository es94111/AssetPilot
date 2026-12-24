package usersettings_test

import (
	"context"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
	"github.com/es94111/AssetPilot/server/internal/usersettings"
)

func setup(t *testing.T) (*store.Store, *testapi.API) {
	s := testdb.New(t)
	testdb.User(t, s, "u")
	return s, testapi.New(t, s, usersettings.Register)
}

const me = "/api/users/me"

func TestMe(t *testing.T) {
	s, a := setup(t)
	a.Want("", "GET", me, "", 401, `{"error":"未登入"}`)
	a.Want("ghost", "GET", me, "", 404, `{"error":"User not found","code":"NotFound"}`)
	a.Want("u", "GET", me, "", 200, `{"id":"u","email":"u@example.test","display_name":"u","timezone":"Asia/Taipei","has_password":false,
		"google_id":"","avatar_url":"","theme_mode":"system","default_currency":"TWD","is_admin":false,"is_active":true,
		"created_at":"2026-01-01T00:00:00.000Z","updated_at":null}`)
	testdb.Exec(t, s, `UPDATE users SET timezone = 'Asia/Tokyo', has_password = 1, google_id = 'g', avatar_url = 'https://a.test/x.png',
		theme_mode = ' DARK ', is_admin = 1, is_active = 0, created_at = '2026-02-03 04:05:06'`)
	testdb.Exec(t, s, `UPDATE user_settings SET default_currency = 'JPY'`)
	a.Want("u", "GET", me, "", 200, `{"id":"u","email":"u@example.test","display_name":"u","timezone":"Asia/Tokyo","has_password":false,
		"google_id":"g","avatar_url":"https://a.test/x.png","theme_mode":"dark","default_currency":"JPY","is_admin":true,"is_active":false,
		"created_at":"2026-02-03T04:05:06.000Z","updated_at":null}`)
	testdb.Exec(t, s, `UPDATE users SET timezone = NULL, google_id = NULL, avatar_url = NULL, theme_mode = NULL, is_admin = NULL, is_active = NULL, created_at = ''`)
	a.Want("u", "GET", me, "", 200, `{"id":"u","email":"u@example.test","display_name":"u","timezone":"Asia/Taipei","has_password":false,
		"google_id":"","avatar_url":"","theme_mode":"system","default_currency":"JPY","is_admin":false,"is_active":true,
		"created_at":"1970-01-01T00:00:00.000Z","updated_at":null}`)
}

func TestTimezone(t *testing.T) {
	s, a := setup(t)
	path := me + "/timezone"
	const invalid = `{"error":"時區格式無效","code":"ValidationError","field":"timezone"}`
	for _, body := range []string{``, `{"timezone":8}`, `{"timezone":"UTC+8"}`, `{"timezone":"PST"}`, `{"timezone":"Mars/Base"}`} {
		a.Want("u", "PATCH", path, body, 400, invalid)
	}
	a.Want("ghost", "PATCH", path, `{"timezone":"Asia/Tokyo"}`, 404, `{"error":"User not found","code":"NotFound"}`)

	agent := strings.Repeat("a", 600) // 原樣存檔，不像其他稽核會截短
	w := a.Do("u", "PATCH", path, `{"timezone":"Asia/Tokyo","source":"auto-detect"}`, "User-Agent", agent)
	got := testapi.Read[map[string]any](t, w, 200)
	if got["timezone"] != "Asia/Tokyo" || got["updated_at"] == nil || len(got) != 12 {
		t.Errorf("%s", w.Body)
	}
	if _, ok := got["default_currency"]; ok {
		t.Error("這個回應沒有 default_currency")
	}
	saved := testdb.One[string](t, s, `SELECT concat_ws('|', user_id, role, action, ip_address, result, is_admin_operation, metadata) FROM data_operation_audit_log WHERE user_agent = $1`, agent)
	if want := `u|user|user.timezone.update|192.0.2.1|success|0|{"from":"Asia/Taipei","to":"Asia/Tokyo","source":"auto-detect"}`; saved != want {
		t.Errorf("稽核是 %s\n應為 %s", saved, want)
	}
	testapi.Read[any](t, a.Do("u", "PATCH", path, `{"timezone":"Asia/Tokyo"}`), 200)
	testapi.Read[any](t, a.Do("u", "PATCH", path, `{"timezone":"UTC","source":"other"}`), 200)
	if n := testdb.One[int](t, s, "SELECT count(*) FROM data_operation_audit_log"); n != 2 {
		t.Errorf("時區沒變時不記稽核，得到 %d 筆", n)
	}
	if source := testdb.One[string](t, s, "SELECT metadata::json->>'source' FROM data_operation_audit_log WHERE metadata LIKE '%UTC%'"); source != "manual" {
		t.Errorf("不認得的來源應記為 manual，得到 %s", source)
	}
	// 沒有設定時區時視為台北，改成台北不算變更，回應照資料庫的 null。
	testdb.Exec(t, s, "UPDATE users SET timezone = NULL")
	if got := testapi.Read[map[string]any](t, a.Do("u", "PATCH", path, `{"timezone":"Asia/Taipei"}`), 200); got["timezone"] != nil {
		t.Errorf("得到 %v", got["timezone"])
	}
}

const (
	defaultPath = "/api/user/settings/default-currency"
	pinnedPath  = "/api/user/settings/pinned-currencies"
)

type currency struct {
	PinnedCurrencies []any
	DefaultCurrency  string
	UpdatedAt        int64
}

func settings(t *testing.T, s *store.Store) string {
	t.Helper()
	return testdb.One[string](t, s, "SELECT pinned_currencies || default_currency FROM user_settings WHERE user_id = 'u'")
}

func conflict(version int64) string {
	return fmt.Sprintf(`{"error":"OptimisticLockConflict","serverUpdatedAt":%d,"message":"此筆已被其他裝置修改，請重新整理後再操作"}`, version)
}

func TestDefaultCurrency(t *testing.T) {
	s, a := setup(t)
	const invalid = `{"error":"ValidationError","field":"defaultCurrency","message":"請輸入有效的 ISO 4217 幣別代碼"}`
	for _, body := range []string{``, `{"defaultCurrency":""}`, `{"defaultCurrency":"ZZZ"}`, `{"defaultCurrency":"US"}`, `{"defaultCurrency":false,"currency":"USD"}`, `{"currency":123}`} {
		a.Want("u", "PUT", defaultPath, body, 400, invalid)
	}
	// 還沒有設定時直接建立，不檢查版本。
	first := testapi.Read[currency](t, a.Do("u", "PUT", defaultPath, `{"defaultCurrency":null,"currency":" usd ","expected_updated_at":1}`), 200)
	if first.DefaultCurrency != "USD" || settings(t, s) != `["USD"]USD` {
		t.Errorf("%+v %s", first, settings(t, s))
	}
	a.Want("u", "GET", defaultPath, "", 200, fmt.Sprintf(`{"defaultCurrency":"USD","updatedAt":%d}`, first.UpdatedAt))
	a.Want("u", "PUT", defaultPath, `{"defaultCurrency":"JPY","expectedUpdatedAt":1}`, 409, conflict(first.UpdatedAt))
	a.Want("u", "PUT", defaultPath, `{"defaultCurrency":"JPY","expected_updated_at":"x"}`, 409, conflict(first.UpdatedAt))
	second := testapi.Read[currency](t, a.Do("u", "PUT", defaultPath, fmt.Sprintf(`{"defaultCurrency":"JPY","expected_updated_at":null,"expectedUpdatedAt":"%d"}`, first.UpdatedAt)), 200)
	testapi.Read[currency](t, a.Do("u", "PUT", defaultPath, `{"defaultCurrency":"EUR"}`), 200) // 沒有帶版本就直接覆寫
	if second.UpdatedAt <= first.UpdatedAt || settings(t, s) != `["USD"]EUR` {
		t.Errorf("%+v %s", second, settings(t, s))
	}
	testdb.Exec(t, s, "UPDATE user_settings SET updated_at = NULL")
	a.Want("u", "PUT", defaultPath, `{"defaultCurrency":"JPY","expected_updated_at":1}`, 409, conflict(0))
	testapi.Read[currency](t, a.Do("u", "PUT", defaultPath, `{"defaultCurrency":"JPY","expected_updated_at":0}`), 200)
}

func TestPinnedCurrencies(t *testing.T) {
	s, a := setup(t)
	bad := func(message string) string {
		return fmt.Sprintf(`{"error":"ValidationError","field":"pinnedCurrencies","message":%q}`, message)
	}
	many := `{"pinnedCurrencies":["USD"` + strings.Repeat(`,"USD"`, 50) + `]}`
	for _, body := range []string{``, `{"pinnedCurrencies":[]}`, `{"pinnedCurrencies":"USD"}`, many} {
		a.Want("u", "PUT", pinnedPath, body, 400, bad("常用幣別數量需介於 1~50"))
	}
	a.Want("u", "PUT", pinnedPath, `{"pinnedCurrencies":["USD","US"]}`, 400, bad("幣別格式不正確：US"))
	a.Want("u", "PUT", pinnedPath, `{"pinnedCurrencies":[null]}`, 400, bad("幣別格式不正確：null"))
	a.Want("u", "PUT", pinnedPath, `{"pinnedCurrencies":[" USD"]}`, 400, bad("幣別格式不正確： USD"))

	first := testapi.Read[currency](t, a.Do("u", "GET", pinnedPath, ""), 200)
	if fmt.Sprintf("%v%s", first.PinnedCurrencies, first.DefaultCurrency) != "[TWD]TWD" {
		t.Errorf("第一次讀取應建立預設值：%+v", first)
	}
	a.Want("u", "PUT", pinnedPath, `{"pinnedCurrencies":["USD"],"expected_updated_at":1}`, 409, conflict(first.UpdatedAt))
	testdb.Exec(t, s, "UPDATE user_settings SET default_currency = 'usd'")
	got := testapi.Read[currency](t, a.Do("u", "PUT", pinnedPath, fmt.Sprintf(`{"pinnedCurrencies":["jpy","USD","JPY","XYZ"],"expected_updated_at":%d}`, first.UpdatedAt)), 200)
	if fmt.Sprint(got.PinnedCurrencies) != "[TWD JPY USD XYZ]" || got.DefaultCurrency != "USD" || settings(t, s) != `["TWD","JPY","USD","XYZ"]USD` {
		t.Errorf("%+v %s", got, settings(t, s))
	}
	a.Want("u", "GET", pinnedPath, "", 200, fmt.Sprintf(`{"pinnedCurrencies":["TWD","JPY","USD","XYZ"],"defaultCurrency":"USD","updatedAt":%d}`, got.UpdatedAt))
	testdb.Exec(t, s, "UPDATE user_settings SET pinned_currencies = '{}', default_currency = 'zzz', updated_at = NULL")
	a.Want("u", "GET", pinnedPath, "", 200, `{"pinnedCurrencies":["TWD"],"defaultCurrency":"zzz","updatedAt":0}`)

	testdb.Exec(t, s, "DELETE FROM user_settings")
	if got := testapi.Read[currency](t, a.Do("u", "PUT", pinnedPath, `{"pinnedCurrencies":["USD","TWD"]}`), 200); got.DefaultCurrency != "TWD" || settings(t, s) != `["USD","TWD"]TWD` {
		t.Errorf("%+v %s", got, settings(t, s))
	}
}

// 同一毫秒內的兩次修改或主機往回校時，版本仍要往前，拿著舊版本的裝置才會得到 409。
func TestCurrencyVersionAdvances(t *testing.T) {
	s, a := setup(t)
	testapi.Read[currency](t, a.Do("u", "GET", pinnedPath, ""), 200)
	version := time.Now().Add(time.Hour).UnixMilli()
	testdb.Exec(t, s, "UPDATE user_settings SET updated_at = $1", version)
	for _, c := range [][2]string{{defaultPath, `{"defaultCurrency":"USD"}`}, {pinnedPath, `{"pinnedCurrencies":["USD"]}`}} {
		version++
		got := testapi.Read[currency](t, a.Do("u", "PUT", c[0], c[1]), 200)
		if saved := testdb.One[int64](t, s, "SELECT updated_at FROM user_settings"); got.UpdatedAt != version || saved != version {
			t.Errorf("%s 回應 %d，資料庫是 %d，應為 %d", c[0], got.UpdatedAt, saved, version)
		}
	}
}

func TestDashboard(t *testing.T) {
	const path = "/api/user/settings/dashboard"
	s, a := setup(t)
	type state = usersettings.Dashboard
	read := func(w *httptest.ResponseRecorder, status int) state {
		t.Helper()
		if got := w.Header().Get("Cache-Control"); got != "private, no-store" {
			t.Errorf("Cache-Control 是 %q", got)
		}
		return testapi.Read[state](t, w, status)
	}
	if got := read(a.Do("u", "GET", path, ""), 200); got.UpdatedAt != 0 || got.Layout.ModuleOrder[0] != "summary" || len(got.Layout.HiddenModules) != 7 {
		t.Errorf("預設版面：%+v", got)
	}
	testdb.Exec(t, s, `INSERT INTO user_settings (user_id, dashboard_layout, dashboard_layout_updated_at) VALUES ('u', '{"moduleOrder":["assets"],"hiddenModules":[]}', 5)`)
	if got := read(a.Do("u", "GET", path, ""), 200); got.UpdatedAt != 5 || strings.Join(got.Layout.ModuleOrder[:3], ",") != "summary,assets,heatmap" {
		t.Errorf("資料庫的舊設定：%+v", got)
	}

	a.Want("u", "PUT", path, `{"layout":"x"}`, 400, `{"error":"ValidationError","field":"layout","message":"Dashboard layout is required"}`)
	for _, body := range []string{`{"layout":{}}`, `{"layout":{},"expectedUpdatedAt":-1}`, `{"layout":{},"expected_updated_at":"x"}`} {
		a.Want("u", "PUT", path, body, 400, `{"error":"ValidationError","field":"expectedUpdatedAt","message":"Dashboard version is required"}`)
	}
	a.Want("u", "PUT", path, `{"layout":{},"expectedUpdatedAt":4}`, 409,
		`{"error":"OptimisticLockConflict","serverUpdatedAt":5,"message":"This dashboard changed after you opened it. Refresh and try again."}`)

	w := a.Do("u", "PUT", path, `{"layout":{"moduleOrder":["recent"],"hiddenModules":["assets"]},"expectedUpdatedAt":5}`)
	saved := read(w, 200)
	cookie := w.Header().Get("Set-Cookie")
	name := usersettings.DashboardCookieName("u")
	if !strings.HasPrefix(cookie, name+"=%257B%2522layout%2522") || !strings.Contains(cookie, "; Path=/; ") || !strings.Contains(cookie, "Max-Age=31536000") ||
		!strings.HasSuffix(cookie, "; HttpOnly; SameSite=Lax") {
		t.Errorf("Cookie 是 %s", cookie)
	}
	value, _, _ := strings.Cut(cookie, ";")
	if got := read(a.Do("u", "GET", path, "", "Cookie", value), 200); got.UpdatedAt != saved.UpdatedAt || got.Layout.ModuleOrder[0] != "recent" || got.Layout.HiddenModules[0] != "assets" {
		t.Errorf("寫入的 Cookie 應讀得回來：%+v，存的是 %+v", got, saved)
	}
	future := saved.UpdatedAt + 1e9
	w = a.Do("u", "PUT", path, fmt.Sprintf(`{"layout":{},"expectedUpdatedAt":%.0f}`, future), "Cookie", name+`={"layout":{"moduleOrder":[]},"updatedAt":`+fmt.Sprintf("%.0f}", future))
	if got := read(w, 200); got.UpdatedAt != future+1 {
		t.Errorf("版本一定要往前：%.0f", got.UpdatedAt)
	}
}

// race 比較正式的 API 和「先讀、再檢查、最後寫」但不鎖資料列的寫法。
func race(t *testing.T, table, seed string, request func(a *testapi.API, i int) *http.Request, unlocked func(ctx context.Context, tx pgx.Tx, i int) error, check func(t *testing.T, s *store.Store, locked bool, got map[int]int)) {
	for _, locked := range []bool{false, true} {
		t.Run(fmt.Sprintf("上鎖=%v", locked), func(t *testing.T) {
			s := testdb.NewSize(t, testdb.Workers)
			testdb.User(t, s, "u")
			testdb.Exec(t, s, seed)
			testdb.SlowWrites(t, s, table)
			testdb.Warm(t, s, testdb.Workers)
			a := testapi.New(t, s, usersettings.Register)
			if locked {
				check(t, s, true, testdb.Statuses(testdb.Contend(t, s, a, func(i int) *http.Request { return request(a, i) })))
				return
			}
			testdb.Together(testdb.Workers, func(i int) {
				if err := s.InTx(t.Context(), func(tx pgx.Tx) error { return unlocked(t.Context(), tx, i) }); err != nil {
					t.Error(err)
				}
			})
			check(t, s, false, nil)
		})
	}
}

// 用同一個版本同時修改，只有第一個成功。對照組用一個文字欄位的長度記下寫入次數。
func TestCurrencyVersionTogether(t *testing.T) {
	const seed = `INSERT INTO user_settings (user_id, pinned_currencies, default_currency, updated_at) VALUES ('u', '["TWD"]', 'TWD', 1)`
	for _, c := range []struct{ path, body string }{
		{defaultPath, `{"defaultCurrency":"USD","expected_updated_at":1}`}, {pinnedPath, `{"pinnedCurrencies":["USD"],"expected_updated_at":1}`},
	} {
		t.Run(c.path, func(t *testing.T) {
			race(t, "user_settings", seed,
				func(a *testapi.API, _ int) *http.Request { return a.Request("u", "PUT", c.path, c.body) },
				func(ctx context.Context, tx pgx.Tx, i int) error {
					var version int
					if err := tx.QueryRow(ctx, "SELECT updated_at FROM user_settings").Scan(&version); err != nil || version != 1 {
						return err
					}
					_, err := tx.Exec(ctx, "UPDATE user_settings SET updated_at = $1, invoice_allocation_method = invoice_allocation_method || 'x'", i+2)
					return err
				},
				func(t *testing.T, s *store.Store, locked bool, got map[int]int) {
					if locked && (got[200] != 1 || got[409] != testdb.Workers-1) {
						t.Errorf("回應 %v", got)
					}
					if !locked && testdb.One[int](t, s, "SELECT length(invoice_allocation_method) - length('proportional') FROM user_settings") < 2 {
						t.Error("對照組沒有重現重複修改，這個測試抓不到問題")
					}
				})
		})
	}
}

func TestTimezoneTogether(t *testing.T) {
	race(t, "users", "SELECT 1",
		func(a *testapi.API, _ int) *http.Request {
			return a.Request("u", "PATCH", me+"/timezone", `{"timezone":"Asia/Tokyo"}`)
		},
		func(ctx context.Context, tx pgx.Tx, i int) error {
			var zone string
			if err := tx.QueryRow(ctx, "SELECT timezone FROM users").Scan(&zone); err != nil || zone == "Asia/Tokyo" {
				return err
			}
			if _, err := tx.Exec(ctx, "UPDATE users SET timezone = 'Asia/Tokyo'"); err != nil {
				return err
			}
			_, err := tx.Exec(ctx, `INSERT INTO data_operation_audit_log (id, user_id, role, action, timestamp, result) VALUES ($1, 'u', 'user', 'x', '', '')`, fmt.Sprint(i))
			return err
		},
		func(t *testing.T, s *store.Store, locked bool, got map[int]int) {
			n := testdb.One[int](t, s, "SELECT count(*) FROM data_operation_audit_log")
			if locked != (n == 1) || locked && got[200] != testdb.Workers {
				t.Errorf("回應 %v，留下 %d 筆稽核", got, n)
			}
		})
}

// 還沒有設定的使用者同時送出，只建立一筆，而且都不會失敗。
func TestCreateSettingsTogether(t *testing.T) {
	s := testdb.NewSize(t, testdb.Workers)
	testdb.User(t, s, "u")
	testdb.SlowWrites(t, s, "user_settings")
	testdb.Warm(t, s, testdb.Workers)
	a := testapi.New(t, s, usersettings.Register)
	got := testdb.Statuses(testdb.Contend(t, s, a, func(i int) *http.Request {
		switch i % 4 {
		case 0:
			return a.Request("u", "PUT", defaultPath, `{"defaultCurrency":"USD"}`)
		case 1:
			return a.Request("u", "PUT", pinnedPath, `{"pinnedCurrencies":["JPY"]}`)
		case 2:
			return a.Request("u", "GET", pinnedPath, "")
		}
		return a.Request("u", "GET", me, "")
	}))
	if got[200] != testdb.Workers || testdb.One[int](t, s, "SELECT count(*) FROM user_settings") != 1 || settings(t, s) != `["TWD","JPY"]USD` {
		t.Errorf("回應 %v，設定 %s", got, settings(t, s))
	}
}
