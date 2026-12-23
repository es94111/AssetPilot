package adminusers_test

import (
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"strings"
	"sync"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testapp"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// lookups 代替 ipinfo.io，並記下每個 IP 查詢的次數。
type lookups struct {
	mu    sync.Mutex
	asked map[string]int
}

func (l *lookups) RoundTrip(r *http.Request) (*http.Response, error) {
	ip := strings.Split(r.URL.Path, "/")[1]
	l.mu.Lock()
	defer l.mu.Unlock()
	l.asked[ip]++
	body := `{"country":"jp"}`
	if ip == "198.51.100.9" {
		body = `{}` // 查不到
	}
	return &http.Response{StatusCode: 200, Header: http.Header{}, Body: io.NopCloser(strings.NewReader(body))}, nil
}

func TestLoginAudit(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	testapp.User(t, s, "root", "super")
	testapp.User(t, s, "plain", "")
	web := &lookups{asked: map[string]int{}}
	a := testapp.New(t, s, testapp.Options{HTTP: web})
	a.Token("root")
	attempt := `INSERT INTO login_attempt_logs (id, user_id, email, login_at, ip_address, country, login_method, is_admin_login, is_success, failure_reason, user_agent) VALUES `
	testdb.Exec(t, s, attempt+`
		('a1', 'plain', 'plain@example.test', 5, '203.0.113.1', '', 'google', 0, 1, '', 'Mozilla/5.0 (Windows NT 10.0) Chrome/120'),
		('a2', '', 'x@example.test', 4, '203.0.113.1', NULL, NULL, NULL, NULL, NULL, NULL),
		('a3', '', 'x@example.test', 3, '198.51.100.9', '', '', 1, 0, 'bad', ''),
		('a4', NULL, '', 2, '10.0.0.1', '', 'passkey', 0, 0, '', ''),
		('a5', '', '', 1, 'unknown', '', 'passkey', 0, 0, '', ''),
		('a6', '', '', 0, '', 'TW', 'passkey', 0, 0, '', '')`)
	row := func(id, user, email, name string, at int, ip, country, method, device, ua string, admin, ok bool, reason string) string {
		return fmt.Sprintf(`{"id":%q,"userId":%s,"email":%q,"displayName":%q,"loginAt":%d,"ipAddress":%q,"country":%q,"loginMethod":%q,"device":%q,"userAgent":%q,"isAdminLogin":%t,"isSuccess":%t,"failureReason":%q}`,
			id, user, email, name, at, ip, country, method, device, ua, admin, ok, reason)
	}
	const unknown = "未知裝置"
	want := `{"scope":"all","logs":[` + strings.Join([]string{
		row("a1", `"plain"`, "plain@example.test", "plain", 5, "203.0.113.1", "JP", "google", "Windows · Chrome", "Mozilla/5.0 (Windows NT 10.0) Chrome/120", false, true, ""),
		row("a2", `""`, "x@example.test", "", 4, "203.0.113.1", "JP", "password", unknown, "", false, false, ""),
		row("a3", `""`, "x@example.test", "", 3, "198.51.100.9", "-", "password", unknown, "", true, false, "bad"),
		row("a4", `null`, "", "", 2, "10.0.0.1", "LOCAL", "passkey", unknown, "", false, false, ""),
		row("a5", `""`, "", "", 1, "unknown", "-", "passkey", unknown, "", false, false, ""),
		row("a6", `""`, "", "", 0, "unknown", "TW", "passkey", unknown, "", false, false, ""),
	}, ",") + `]}`
	a.Want("root", "GET", "/api/admin/login-audit", nil, 200, want)
	a.Want("root", "GET", "/api/admin/login-audit?scope=all", nil, 200, want)
	if web.asked["203.0.113.1"] != 1 || web.asked["198.51.100.9"] != 1 || len(web.asked) != 2 {
		t.Errorf("每個外部 IP 應只查一次：%v", web.asked)
	}
	// 查到的存起來，查不到的留白，下次再查。
	if got := testdb.One[string](t, s, "SELECT string_agg(id || '=' || COALESCE(country, '?'), ' ' ORDER BY id) FROM login_attempt_logs"); got != "a1=JP a2=JP a3= a4=LOCAL a5= a6=TW" {
		t.Errorf("存入的國家 %s", got)
	}

	testdb.Exec(t, s, `INSERT INTO login_audit_logs (id, user_id, email, login_at, ip_address, country, login_method, is_admin_login, user_agent, device_id)
		SELECT 'r' || lpad(i::text, 3, '0'), 'root', '', i, '203.0.113.1', 'JP', 'google', (i % 2), '', 'dev' FROM generate_series(1, 450) i`)
	testdb.Exec(t, s, `INSERT INTO login_audit_logs (id, user_id, email, login_at, ip_address, is_admin_login) VALUES ('other', 'plain', '', 9999, '1.1.1.1', 1)`)
	type list struct {
		Scope string `json:"scope"`
		Logs  []struct {
			ID           string `json:"id"`
			LoginAt      int64  `json:"loginAt"`
			DeviceID     string `json:"deviceId"`
			IsAdminLogin bool   `json:"isAdminLogin"`
		} `json:"logs"`
	}
	for _, path := range []string{"/api/admin/login-audit?scope=admin-self", "/api/admin/login-audit?scope=ADMIN_SELF"} {
		var own list
		w := a.Do("root", "GET", path, nil)
		if err := json.Unmarshal(w.Body.Bytes(), &own); err != nil || own.Scope != "admin-self" || len(own.Logs) != 200 || own.Logs[0].ID != "r449" || own.Logs[199].ID != "r051" {
			t.Errorf("%s 得到 %d 筆 %s", path, len(own.Logs), w.Body.String()[:min(200, w.Body.Len())])
		}
	}
	var own list
	if err := json.Unmarshal(a.Do("root", "GET", "/api/user/login-audit", nil).Body.Bytes(), &own); err != nil || len(own.Logs) != 100 ||
		own.Logs[0].LoginAt != 450 || own.Logs[0].IsAdminLogin || !own.Logs[1].IsAdminLogin || own.Logs[0].DeviceID != "dev" {
		t.Errorf("自己的登入紀錄 %d 筆（%v）", len(own.Logs), err)
	}
	a.Want("plain", "GET", "/api/user/login-audit", nil, 200, `{"logs":[{"loginAt":9999,"ipAddress":"1.1.1.1","country":"-","loginMethod":"password","device":"未知裝置","deviceId":"","isAdminLogin":true}]}`)

	testdb.Exec(t, s, `INSERT INTO login_attempt_logs (id, user_id, email, login_at, ip_address, country) SELECT 'b' || i, '', '', 100 + i, '203.0.113.1', 'JP' FROM generate_series(1, 600) i`)
	var all list
	if err := json.Unmarshal(a.Do("root", "GET", "/api/admin/login-audit", nil).Body.Bytes(), &all); err != nil || len(all.Logs) != 500 || all.Logs[0].ID != "b600" {
		t.Errorf("所有登入嘗試 %d 筆（%v）", len(all.Logs), err)
	}
}

func TestDeleteLogins(t *testing.T) {
	t.Parallel()
	s := testdb.NewSize(t, testdb.Workers)
	testapp.User(t, s, "root", "super")
	a := testapp.New(t, s, testapp.Options{})
	testdb.Exec(t, s, `INSERT INTO login_audit_logs (id, user_id, email, login_at, ip_address) SELECT id, 'u', '', 1, '' FROM unnest(ARRAY['one', 'both', 'ts:1', 'x1']) id`)
	testdb.Exec(t, s, `INSERT INTO login_attempt_logs (id, email, login_at, ip_address) SELECT id, '', 1, '' FROM unnest(ARRAY['try', 'both', '5', 'x2']) id`)
	left := func() string {
		return testdb.One[string](t, s, `SELECT COALESCE((SELECT string_agg(id, ',' ORDER BY id) FROM login_audit_logs), '') || ' ' || COALESCE((SELECT string_agg(id, ',' ORDER BY id) FROM login_attempt_logs), '')`)
	}
	one := func(id string, status int, want string) {
		t.Helper()
		a.Want("root", "DELETE", "/api/admin/login-audit/"+id, nil, status, want)
	}
	one("absent", 404, reject("登入紀錄不存在"))
	one("ts:1", 400, reject("缺少紀錄 ID"))
	one("rid:1", 400, reject("缺少紀錄 ID"))
	one("%20", 400, reject("缺少紀錄 ID"))
	one("%20one%20", 200, `{"deleted":1}`)
	if got := lastAudit(t, s, "admin.login_audit.delete"); got != `root super_admin 1 {"log_id":"one","deleted_count":1}` {
		t.Errorf("稽核內容 %s", got)
	}
	one("both", 200, `{"deleted":1}`) // 兩邊都有時先刪登入紀錄
	if got := left(); got != "ts:1,x1 5,both,try,x2" {
		t.Errorf("剩下 %s", got)
	}

	type m = map[string]any
	batch := func(body any, status int, want string) {
		t.Helper()
		a.Want("root", "POST", "/api/admin/login-audit/batch-delete", body, status, want)
	}
	many := func(n int) []string {
		ids := make([]string, n)
		for i := range ids {
			ids[i] = fmt.Sprintf("many-%d", i)
		}
		return ids
	}
	const confirm = "DELETE_LOGIN_AUDIT_LOGS"
	batch(m{"ids": []string{"x1"}}, 400, reject("批次刪除登入紀錄需帶 confirm=DELETE_LOGIN_AUDIT_LOGS 確認參數"))
	batch(m{"confirm": confirm, "ids": "x1"}, 400, reject("請選擇要刪除的紀錄"))
	batch(m{"confirm": confirm, "ids": []any{nil, " ", ""}}, 400, reject("請選擇要刪除的紀錄"))
	batch(m{"confirm": confirm, "ids": many(501)}, 400, reject("單次最多刪除 500 筆登入紀錄"))
	batch(m{"confirm": confirm, "ids": many(500)}, 200, `{"deleted":0}`)
	testdb.Exec(t, s, "DELETE FROM data_operation_audit_log")
	batch(m{"confirm": confirm, "ids": []any{"x1", " x1 ", "x2", "ts:1", 5, "none", nil}}, 200, `{"deleted":3}`)
	if got := lastAudit(t, s, "admin.login_audit.batch_delete"); got != `root super_admin 1 {"requested_count":5,"deleted_count":3}` {
		t.Errorf("稽核內容 %s", got)
	}
	if got := left(); got != "ts:1 both,try" {
		t.Errorf("剩下 %s", got)
	}

	// 20 個請求同時刪除同一筆，只有一個成功。刪除本身就是檢查，不需要另外上鎖。
	testdb.Warm(t, s, testdb.Workers)
	codes := testdb.Statuses(testdb.Contend(t, s, a.Handler, func(int) *http.Request {
		return a.Request("root", "DELETE", "/api/admin/login-audit/try", nil)
	}))
	if codes[200] != 1 || codes[404] != testdb.Workers-1 {
		t.Errorf("同時刪除同一筆得到 %v", codes)
	}
}
