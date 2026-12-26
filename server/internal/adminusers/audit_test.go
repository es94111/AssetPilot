package adminusers_test

import (
	"encoding/json"
	"fmt"
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapp"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// seedAudit 建立 450 筆紀錄，每分鐘一筆，欄位內容依編號輪替。
func seedAudit(t *testing.T, s *store.Store) {
	t.Helper()
	testdb.Exec(t, s, `INSERT INTO data_operation_audit_log (id, user_id, role, action, ip_address, user_agent, "timestamp", result, is_admin_operation, metadata)
		SELECT 'log' || lpad(i::text, 3, '0'), (ARRAY['root', 'plain', 'gone'])[i % 3 + 1], 'user', (ARRAY['a.one', 'a.two', 'b.one', '=cmd'])[i % 4 + 1],
			CASE WHEN i % 5 > 0 THEN '203.0.113.' || i % 5 END, CASE WHEN i % 7 > 0 THEN '瀏覽器,"' || i % 7 || '"' END,
			to_char(TIMESTAMP '2026-12-01' + i * INTERVAL '1 minute', 'YYYY-MM-DD"T"HH24:MI:SS".000Z"'),
			(ARRAY['success', 'failed', 'rolled_back', 'other'])[i % 4 + 1], CASE WHEN i % 6 > 0 THEN i % 2 END,
			(ARRAY['{"z":1.50,"a":[1,2]}', '', NULL, 'not json', 'null', '{"a":1,"a":2}', '"text"', ' {"b": 1e2} '])[i % 8 + 1]
		FROM generate_series(1, 450) i`)
}

var auditQueries = []string{
	"", "page=2", "page=9&pageSize=50", "page=10", "page=0", "page=-3", "page=2.9", "page=%203x", "page=abc", "page=", "page=1e2",
	"pageSize=1", "pageSize=0", "pageSize=-5", "pageSize=200", "pageSize=201", "pageSize=9999&page=3", "pageSize=x&page=2", "pageSize=7&page=65",
	"action=a.one", "action=a.one,b.one", "action=%20a.two%20,,%20", "action=,", "action=%3Dcmd", "action=a.one&action=b.one", "action=A.ONE",
	"result=success", "result=failed", "result=rolled_back", "result=other", "result=SUCCESS", "result=",
	"start=2026-12-01T03:00:00.000Z", "end=2026-12-01T03:00:00.000Z", "start=2026-12-01T01:00:00.000Z&end=2026-12-01T01:10:00.000Z",
	"start=2026-12-01T05", "end=2026-12-01", "start=zzz", "user_id=plain", "user_id=gone&action=a.two&result=failed&page=2&pageSize=5",
	"user_id=nobody", "user_id=+plain", "user_id=100%25;x", "user_id=%zz", "foo=1;user_id=plain",
}

func TestDataAudit(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	testapp.User(t, s, "root", "super")
	testapp.User(t, s, "plain", "")
	seedAudit(t, s)
	a := testapp.New(t, s, testapp.Options{})

	var paths []string
	for _, q := range auditQueries {
		paths = append(paths, "/api/admin/data-audit?"+q, "/api/user/data-audit?"+q)
		if !strings.HasPrefix(q, "page") { // 匯出不分頁
			paths = append(paths, "/api/admin/data-audit/export?"+q)
		}
	}
	// 每個查詢都交給現行 Node 的路由執行一次，狀態碼與內容要相同。500 只比狀態碼。
	want := askNode(t, s, "root", paths)
	compared := 0
	for i, path := range paths {
		w := a.Do("root", "GET", path, nil)
		got := w.Body.String()
		if w.Code != want[i].Status || w.Code != 500 && testapp.Canonical(got) != testapp.Canonical(want[i].Body) {
			t.Errorf("%s\nGo   %d %.300s\nNode %d %.300s", path, w.Code, got, want[i].Status, want[i].Body)
		}
		if w.Code == 200 {
			compared++
		}
	}
	if compared != len(paths) {
		t.Errorf("只有 %d 個查詢成功", compared)
	}

	// 一般使用者只看得到自己的，不能用 user_id 指定別人。
	var page struct {
		Data []struct {
			UserID string `json:"user_id"`
		} `json:"data"`
		Total int `json:"total"`
	}
	if err := json.Unmarshal(a.Do("plain", "GET", "/api/user/data-audit?user_id=root&pageSize=200", nil).Body.Bytes(), &page); err != nil || page.Total != 150 {
		t.Fatalf("自己的紀錄 %d 筆（%v）", page.Total, err)
	}
	for _, row := range page.Data {
		if row.UserID != "plain" {
			t.Fatalf("看到 %s 的紀錄", row.UserID)
		}
	}
	w := a.Do("root", "GET", "/api/admin/data-audit/export?user_id=plain&pageSize=1", nil)
	if n := strings.Count(w.Body.String(), "\r\n"); n != 151 || w.Header().Get("Content-Type") != "text/csv; charset=utf-8" ||
		w.Header().Get("Content-Disposition") != `attachment; filename="audit-log-`+testapp.Now.Format("20060102150405")+`.csv"` {
		t.Errorf("匯出 %d 行，標頭 %v", n, w.Header())
	}
	if !strings.Contains(w.Body.String(), ",'=cmd,") {
		t.Error("公式開頭的內容沒有跳脫")
	}
}

// 金鑰輪替停止、初始化和復原碼的失敗存成 failure，其他存成 failed。篩選「失敗」時兩種都要找得到。
func TestFailedFilterFindsBothSpellings(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	testapp.User(t, s, "root", "super")
	testdb.Exec(t, s, `INSERT INTO data_operation_audit_log (id, user_id, role, action, "timestamp", result)
		SELECT r, 'system', 'system', 'keyring.rotation.paused', '2026-12-01T00:00:00.000Z', r FROM unnest(ARRAY['success', 'failed', 'failure', 'rolled_back', 'cancelled']) r`)
	a := testapp.New(t, s, testapp.Options{})
	for _, path := range []string{"/api/admin/data-audit?result=failed", "/api/admin/data-audit/export?result=failed"} {
		body := a.Do("root", "GET", path, nil).Body.String()
		for result, want := range map[string]bool{"success": false, "failed": true, "failure": true, "rolled_back": false, "cancelled": false} {
			if got := strings.Contains(body, result); got != want {
				t.Errorf("%s：%s 找到了嗎 %v，應該是 %v", path, result, got, want)
			}
		}
	}
}

func TestRetentionAndPurge(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	testapp.User(t, s, "root", "super")
	a := testapp.New(t, s, testapp.Options{})
	const retention, purge = "/api/admin/data-audit/retention", "/api/admin/data-audit/purge"
	type m = map[string]any
	confirm := m{"confirm": "PURGE_EXPIRED_AUDIT_LOGS"}
	testdb.Exec(t, s, "UPDATE system_settings SET audit_log_retention_days = NULL")
	a.Want("root", "GET", retention, nil, 200, `{"retention_days":"90"}`)
	for _, bad := range []any{nil, m{}, m{"retention_days": "3"}, m{"retention_days": " 30"}, m{"retention_days": true}, []byte("not json")} {
		a.Want("root", "PUT", retention, bad, 400, reject("retention_days 必須為 30 / 90 / 180 / 365 / forever 之一"))
	}
	a.Want("root", "PUT", retention, m{"retention_days": "forever"}, 200, `{"ok":true,"retention_days":"forever"}`)
	a.Want("root", "PUT", retention, m{"retention_days": 30}, 200, `{"ok":true,"retention_days":"30"}`)
	a.Want("root", "GET", retention, nil, 200, `{"retention_days":"30"}`)
	if got := testdb.One[string](t, s, "SELECT string_agg(user_id || ' ' || metadata, '|' ORDER BY metadata) FROM data_operation_audit_log WHERE action = 'admin.audit.retention_update'"); got !=
		`root {"retention_days":"30"}|root {"retention_days":"forever"}` {
		t.Errorf("修改保留天數的稽核是 %s", got)
	}
	if got := testdb.One[string](t, s, "SELECT updated_by || ' ' || updated_at FROM system_settings"); got != fmt.Sprintf("root %d", testapp.Now.UnixMilli()) {
		t.Errorf("更新者與時間 %s", got)
	}

	testdb.Exec(t, s, `INSERT INTO data_operation_audit_log (id, user_id, role, action, "timestamp", result) VALUES
		('old', 'u', 'user', 'x', '2026-11-23T03:59:59.999Z', 'success'), ('edge', 'u', 'user', 'x', '2026-11-23T04:00:00.000Z', 'success')`)
	for _, bad := range []any{nil, m{"confirm": true}, m{"confirm": "purge"}, []byte("[]")} {
		a.Want("root", "POST", purge, bad, 400, reject("清除逾期稽核紀錄需帶 confirm=PURGE_EXPIRED_AUDIT_LOGS 確認參數"))
	}
	testdb.Exec(t, s, "UPDATE system_settings SET audit_log_retention_days = '7'")
	a.Want("root", "POST", purge, confirm, 400, reject("稽核保留天數設定值無效，未刪除任何紀錄，請先修正保留設定"))
	testdb.Exec(t, s, "UPDATE system_settings SET audit_log_retention_days = 'forever'")
	a.Want("root", "POST", purge, confirm, 200, `{"ok":true,"deleted":0,"retention_days":"forever","cutoff":null}`)
	if got := lastAudit(t, s, "admin.audit.purge"); got != `root super_admin 1 {"deleted_count":0,"retention_days":"forever","cutoff":null}` {
		t.Errorf("稽核內容 %s", got)
	}
	testdb.Exec(t, s, "UPDATE system_settings SET audit_log_retention_days = '30'")
	testdb.Exec(t, s, "DELETE FROM data_operation_audit_log WHERE action = 'admin.audit.purge'")
	a.Want("root", "POST", purge, confirm, 200, `{"ok":true,"deleted":1,"retention_days":"30","cutoff":"2026-11-23T04:00:00.000Z"}`)
	if got := lastAudit(t, s, "admin.audit.purge"); got != `root super_admin 1 {"deleted_count":1,"retention_days":"30","cutoff":"2026-11-23T04:00:00.000Z"}` {
		t.Errorf("稽核內容 %s", got)
	}
	if got := testdb.One[string](t, s, `SELECT string_agg(id, ',') FROM data_operation_audit_log WHERE action = 'x'`); got != "edge" {
		t.Errorf("剩下 %s", got)
	}
}

// 清除時正好把保留天數改長，不能照舊的天數刪除。
func TestPurgeSeesNewRetention(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	testapp.User(t, s, "root", "super")
	a := testapp.New(t, s, testapp.Options{})
	testdb.Exec(t, s, "UPDATE system_settings SET audit_log_retention_days = '30'")
	testdb.Exec(t, s, `INSERT INTO data_operation_audit_log (id, user_id, role, action, "timestamp", result) VALUES ('old', 'u', 'user', 'x', '2026-11-01T00:00:00.000Z', 'success')`)
	a.Token("root")
	tx, err := s.Pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	if _, err := tx.Exec(t.Context(), "UPDATE system_settings SET audit_log_retention_days = '365'"); err != nil {
		t.Fatal(err)
	}
	done := make(chan string)
	go func() {
		done <- a.Do("root", http.MethodPost, "/api/admin/data-audit/purge", map[string]string{"confirm": "PURGE_EXPIRED_AUDIT_LOGS"}).Body.String()
	}()
	for testapp.Waiting(t, s) == 0 {
		time.Sleep(10 * time.Millisecond)
	}
	if err := tx.Commit(t.Context()); err != nil {
		t.Fatal(err)
	}
	if got := <-done; !strings.Contains(got, `"deleted":0`) || !strings.Contains(got, `"365"`) {
		t.Errorf("清除結果 %s", got)
	}
}
