package adminsystem_test

import (
	"context"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const settings = "/api/admin/system-settings"

const defaults = `"publicRegistration":true,"allowedRegistrationEmails":[],"adminIpAllowlist":[],"routeAuditMode":"security",
	"transactionPhotoStorage":null,"transactionPhotoMaxBytes":null,"stockAutoUpdateEnabled":true,"stockAutoUpdateIntervalMin":10,"invitedRegistration":"admin"`

func TestSettings(t *testing.T) {
	s := open(t, testdb.New(t), nil)
	s.want("root", "GET", settings, "", 200, `{`+defaults+`,"stockAutoUpdateLastRun":0,"stockAutoUpdateLastSummary":""}`)
	s.want("root", "PUT", settings, `{"publicRegistration":true}`, 200, `{"success":true,`+defaults+`}`)
	if got := s.audits(); got != "" {
		t.Errorf("沒有改變時不應留下稽核：%s", got)
	}
	s.want("root", "PUT", settings, `{"stockAutoUpdateIntervalMin":5,"adminIpAllowlist":["203.0.113.9"," ::FFFF:203.0.113.10 ","203.0.113.9"],"publicRegistration":false,
		"allowedRegistrationEmails":"A@example.test, 壞的\n*@example.test","transactionPhotoStorage":" s3 ","transactionPhotoMaxBytes":100,"routeAuditMode":"minimal","stockAutoUpdateEnabled":false}`,
		200, `{"success":true,"publicRegistration":false,"allowedRegistrationEmails":["a@example.test","*@example.test"],"adminIpAllowlist":["203.0.113.9","203.0.113.10"],
		"routeAuditMode":"minimal","transactionPhotoStorage":"s3","transactionPhotoMaxBytes":100,"stockAutoUpdateEnabled":false,"stockAutoUpdateIntervalMin":5,"invitedRegistration":"admin"}`)
	if got, want := s.audits(), `root admin.system_settings.update {"changed_fields":"publicRegistration, allowedRegistrationEmails, adminIpAllowlist, routeAuditMode, transactionPhotoStorage, transactionPhotoMaxBytes, stockAutoUpdateEnabled, stockAutoUpdateIntervalMin"}`; got != want {
		t.Errorf("稽核是 %s\n應為 %s", got, want)
	}
	stored := func() string {
		return testdb.One[string](t, s.db, `SELECT concat_ws('|', public_registration, replace(allowed_registration_emails, E'\n', ','), replace(admin_ip_allowlist, E'\n', ','),
			route_audit_mode, transaction_photo_storage, transaction_photo_max_bytes, stock_auto_update_enabled, stock_auto_update_interval_min, updated_at, updated_by) FROM system_settings`)
	}
	const saved = "0|a@example.test,*@example.test|203.0.113.9,203.0.113.10|minimal|s3|100|0|5|1798000000000|root"
	if got := stored(); got != saved {
		t.Errorf("資料庫是 %s\n應為 %s", got, saved)
	}
	// 只送一欄時，其他欄位不可以被重置。
	if w := s.do("root", "PUT", settings, `{"stockAutoUpdateEnabled":true}`); w.Code != 200 || stored() != strings.Replace(saved, "|0|5|", "|1|5|", 1) {
		t.Errorf("%d %s", w.Code, stored())
	}
	s.audits()
	for body, message := range map[string]string{
		``: "請求內容必須為 JSON 物件", `[]`: "請求內容必須為 JSON 物件", `{}`: "必須提供至少一個要更新的設定欄位",
		`{"stockAutoUpdateEnabled":1,"publicRegistration":1}`: "publicRegistration 必須為布林值", // 依固定順序檢查
	} {
		s.want("root", "PUT", settings, body, 400, fail(message))
	}
	if w := s.do("root", "PUT", settings, `{"transactionPhotoMaxBytes":1e21}`); w.Code != 500 {
		t.Errorf("超過資料庫上限應和 Node 一樣是 500，得到 %d %s", w.Code, w.Body)
	}
	if got := s.audits(); got != "" || stored() != strings.Replace(saved, "|0|5|", "|1|5|", 1) {
		t.Errorf("失敗的請求改了資料：%s %s", got, stored())
	}
}

// 環境變數的 IP 也會列出來，但不寫進資料庫。
func TestSettingsIncludeEnvironmentIPs(t *testing.T) {
	s := open(t, testdb.New(t), map[string]string{"ADMIN_IP_ALLOWLIST": "203.0.113.9"})
	w := s.do("root", "PUT", settings, `{"adminIpAllowlist":["203.0.113.20"]}`)
	if w.Code != 200 || !strings.Contains(w.Body.String(), `"adminIpAllowlist":["203.0.113.9","203.0.113.20"]`) {
		t.Errorf("%d %s", w.Code, w.Body)
	}
	if got := testdb.One[string](t, s.db, "SELECT admin_ip_allowlist FROM system_settings"); got != "203.0.113.20" {
		t.Errorf("資料庫是 %s", got)
	}
}

// 20 個管理員同時把同一欄改成同一個值，只有第一個真的改變設定，稽核只能有一筆。
func TestSettingsTogether(t *testing.T) {
	for _, locked := range []bool{false, true} {
		t.Run(fmt.Sprintf("上鎖=%v", locked), func(t *testing.T) {
			const conns = testdb.Workers + 2
			db := testdb.NewSize(t, conns)
			if !locked {
				testdb.DisableLocks(t, db)
			}
			s := open(t, db, nil)
			testdb.Warm(t, s.Deps.Store, conns)
			responses := s.gated("system_settings", func(int) *http.Request {
				return s.request("root", "PUT", settings, `{"publicRegistration":false}`)
			})
			if got := testdb.Statuses(responses); got[200] != testdb.Workers {
				t.Fatalf("應全部成功：%v", got)
			}
			n := testdb.One[int](t, db, "SELECT count(*) FROM data_operation_audit_log WHERE action = 'admin.system_settings.update'")
			if locked != (n == 1) {
				t.Errorf("上鎖=%v 時留下 %d 筆稽核", locked, n)
			}
		})
	}
}

// gated 同時送出 Workers 個請求，等每一個都已完成或卡在鎖上，才放行 table 的寫入。
// 每個請求都已經讀完、還沒寫入，所以不上鎖的對照組一定會出錯。
func (s *site) gated(table string, request func(i int) *http.Request) []*httptest.ResponseRecorder {
	s.t.Helper()
	gate, err := s.db.Pool.Begin(s.t.Context())
	if err != nil {
		s.t.Fatal(err)
	}
	defer func() { _ = gate.Rollback(context.WithoutCancel(s.t.Context())) }()
	if _, err := gate.Exec(s.t.Context(), "LOCK TABLE "+table+" IN SHARE MODE"); err != nil {
		s.t.Fatal(err)
	}
	requests, responses := make([]*http.Request, testdb.Workers), make([]*httptest.ResponseRecorder, testdb.Workers)
	for i := range requests {
		requests[i], responses[i] = request(i), httptest.NewRecorder()
	}
	var done atomic.Int64
	finished := make(chan struct{})
	go func() {
		defer close(finished)
		testdb.Together(testdb.Workers, func(i int) {
			defer done.Add(1)
			s.Handler.ServeHTTP(responses[i], requests[i])
		})
	}()
	ready := false
	for range 2000 {
		waiting := testdb.One[int](s.t, s.db, "SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'")
		if ready = int(done.Load())+waiting >= testdb.Workers; ready {
			break
		}
		time.Sleep(10 * time.Millisecond)
	}
	if err := gate.Commit(s.t.Context()); err != nil {
		s.t.Fatal(err)
	}
	<-finished
	if !ready {
		s.t.Error("不是每個請求都走到寫入前")
	}
	return responses
}
