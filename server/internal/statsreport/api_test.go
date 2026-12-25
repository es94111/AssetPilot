package statsreport_test

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// shared 建立共用帳本 team：u2 是擁有者、u1 可以編輯，資料屬於 team-data。
func shared(t *testing.T, db *store.Store) {
	t.Helper()
	testdb.User(t, db, "team-data")
	testdb.Exec(t, db, `INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, timezone, is_shared, created_at) VALUES ('team', '家用', 'u2', 'team-data', 'Asia/Taipei', 1, 1)`)
	testdb.Exec(t, db, `INSERT INTO ledger_members (ledger_id, user_id, role) VALUES ('team', 'u2', 'owner'), ('team', 'u1', 'editor')`)
}

func created(t *testing.T, w *httptest.ResponseRecorder) string {
	t.Helper()
	var v struct {
		ID string `json:"id"`
	}
	if err := json.Unmarshal(w.Body.Bytes(), &v); err != nil || w.Code != 201 || !strings.HasPrefix(v.ID, "rs_1798000000000_") || len(v.ID) != len("rs_1798000000000_")+8 {
		t.Fatalf("得到 %d %s", w.Code, w.Body)
	}
	return v.ID
}

func TestAdminSchedules(t *testing.T) {
	db := testdb.New(t)
	users(t, db)
	s := open(t, db, nil)
	for body, message := range map[string]string{
		`{"notifyLine":true}`: "LINE 報表已停止提供", `{"enabled":1}`: "enabled 必須為布林值", `{"freq":"daily"}`: "缺少 userId",
		`{"userId":"nobody","freq":"hourly"}`: "freq 須為 daily/weekly/monthly", `{"userId":"nobody","freq":"daily","notifyEmail":false}`: "指定的使用者不存在",
		`{"userId":"u1","freq":"daily","notifyEmail":false}`: "請啟用 Email 報表",
	} {
		s.want("root", "POST", admins, body, 400, fail(message))
	}
	w := s.do("root", "POST", admins, `{"userId":" u1 ","freq":"monthly","hour":"99","minute":"30abc","weekday":null,"dayOfMonth":0,"enabled":false,"notifyLine":false}`)
	id := created(t, w)
	const rest = `"userId":"u1","freq":"monthly","hour":23,"weekday":1,"enabled":false,"notifyEmail":true,"lastRun":0,"lastSummary":"","createdAt":1798000000000,`
	full := `{"id":"` + id + `",` + rest + `"minute":30,"dayOfMonth":0,"updatedAt":1798000000000}`
	if canonical(w.Body.String()) != canonical(full) {
		t.Errorf("得到 %s\n應為 %s", w.Body, full)
	}
	if got := row(t, db, id, "concat_ws('|', ledger_id, notify_email, notify_line, enabled)"); got != "|1|0|0" {
		t.Errorf("資料庫是 %s", got)
	}
	s.want("root", "GET", admins, "", 200, "["+full+"]")
	s.want("root", "GET", admins+"?userId=u1", "", 200, "["+full+"]")
	s.want("root", "GET", admins+"?userId=u2", "", 200, "[]")

	one := admins + "/" + id
	s.ms.Add(5)
	// 後台修改的回應沒有 minute，每月最後一天顯示成 1，也不能改 minute。
	s.want("root", "PUT", one, `{"hour":"8","minute":5}`, 200, `{"id":"`+id+`",`+strings.Replace(rest, `"hour":23`, `"hour":8`, 1)+`"dayOfMonth":1,"updatedAt":1798000000005}`)
	if got := row(t, db, id, "concat_ws('|', minute, day_of_month)"); got != "30|0" {
		t.Errorf("沒有提供的欄位被改掉：%s", got)
	}
	for body, message := range map[string]string{
		`{}`: "請至少更新一個欄位", `{"minute":5}`: "請至少更新一個欄位", `{"enabled":true,"notifyEmail":false}`: "請先啟用 Email 報表", `{"notifyEmail":null}`: "notifyEmail 必須為布林值",
	} {
		s.want("root", "PUT", one, body, 400, fail(message))
	}
	s.want("root", "PUT", admins+"/missing", `{"notifyLine":true}`, 404, fail("排程不存在"))
	s.want("root", "DELETE", admins+"/missing", "", 404, fail("排程不存在"))
	if w := s.do("root", "DELETE", one, ""); w.Code != 204 || w.Body.Len() != 0 {
		t.Errorf("%d %s", w.Code, w.Body)
	}
	s.want("root", "DELETE", one, "", 404, fail("排程不存在"))
	s.want("root", "POST", batch+"/run-now", "", 501, fail("手動執行報表排程需要伺服器程序支援，請使用 node server.js 模式"))
}

func TestOwnSchedules(t *testing.T) {
	db := testdb.New(t)
	users(t, db)
	s := open(t, db, nil)
	shared(t, db)
	personal := created(t, s.do("u1", "POST", mine, `{"freq":"weekly"}`))
	s.want("u1", "GET", mine, "", 200, `[{"id":"`+personal+`","userId":"u1","ledgerId":"personal:u1","freq":"weekly","hour":9,"minute":0,"weekday":1,"dayOfMonth":1,
		"enabled":true,"notifyEmail":true,"lastRun":0,"lastSummary":"","createdAt":1798000000000,"updatedAt":1798000000000}]`)
	s.want("u2", "GET", mine, "", 200, "[]")
	if got := row(t, db, personal, "ledger_id"); got != "personal:u1" {
		t.Errorf("應存下個人帳本：%s", got)
	}
	created(t, s.do("u1", "POST", mine, `{"freq":"daily","ledgerId":" team "}`))
	s.want("u1", "POST", mine, `{"freq":"x","ledgerId":"gone"}`, 400, fail("freq 須為 daily/weekly/monthly"))
	s.want("u1", "POST", mine, `{"freq":"daily","ledgerId":"gone","notifyEmail":false}`, 404, fail("找不到帳本或沒有存取權"))
	s.want("u1", "POST", mine, `{"freq":"daily","ledgerId":"team","notifyEmail":false}`, 400, fail("請啟用 Email 報表"))

	one := mine + "/" + personal
	if w := s.do("u1", "PUT", one, `{"freq":"monthly","minute":5,"dayOfMonth":0,"ledgerId":"team","weekday":"x"}`); w.Code != 200 ||
		row(t, db, personal, "concat_ws('|', freq, hour, minute, weekday, day_of_month, ledger_id)") != "monthly|9|5|1|0|team" || !strings.Contains(w.Body.String(), `"ledgerId":"team"`) {
		t.Errorf("%d %s", w.Code, w.Body)
	}
	s.want("u1", "PUT", one, `{"freq":"hourly"}`, 400, fail("請至少更新一個欄位")) // 不認得的頻率直接略過
	testdb.Exec(t, db, "UPDATE ledger_members SET role = 'viewer' WHERE user_id = 'u1' AND ledger_id = 'team'")
	s.want("u1", "PUT", one, `{"ledgerId":"team"}`, 403, fail("此帳本為唯讀，無法作為通知排程範圍"))
	s.want("u1", "POST", mine, `{"freq":"daily","ledgerId":"team"}`, 403, fail("此帳本為唯讀，無法建立通知排程"))
	s.want("u1", "PUT", one, `{"ledgerId":"gone"}`, 404, fail("找不到帳本或沒有存取權"))

	// 不能碰別人的排程，也看不出它存在。
	for _, method := range []string{"PUT", "DELETE"} {
		s.want("u2", method, one, `{"hour":1}`, 404, fail("排程不存在或無權限"))
		s.want("u2", method, mine+"/missing", `{"hour":1}`, 404, fail("排程不存在或無權限"))
	}
	if w := s.do("u1", "DELETE", one, ""); w.Code != 204 {
		t.Errorf("%d %s", w.Code, w.Body)
	}
}

// 沒收到回應時用同一個 clientRef 再送，不會多一個排程，也就不會每次寄兩封。
func TestCreateScheduleOnce(t *testing.T) {
	db := testdb.NewSize(t, testdb.Workers+2)
	users(t, db)
	s := open(t, db, nil)
	ref := strings.Repeat("ab", 16)
	body := `{"freq":"daily","hour":8,"clientRef":"` + ref + `"}`
	var inserted atomic.Int64
	testdb.Together(testdb.Workers, func(int) {
		w := s.do("u1", "POST", mine, body)
		if w.Code != 201 {
			t.Errorf("%d %s", w.Code, w.Body)
		}
		if strings.Contains(w.Body.String(), `"inserted":true`) {
			inserted.Add(1)
		}
	})
	if inserted.Load() != 1 {
		t.Errorf("有 %d 次說是新增的", inserted.Load())
	}
	// 內容改過再送，回傳的仍是第一次的，由畫面決定要不要更新。
	w := s.do("u1", "POST", mine, `{"freq":"weekly","hour":20,"clientRef":"`+ref+`"}`)
	if w.Code != 201 || !strings.Contains(w.Body.String(), `"freq":"daily"`) || !strings.Contains(w.Body.String(), `"inserted":false`) {
		t.Errorf("%d %s", w.Code, w.Body)
	}
	if w := s.do("u2", "POST", mine, body); w.Code != 201 || !strings.Contains(w.Body.String(), `"inserted":true`) { // 別人用同一個編號互不相干
		t.Errorf("%d %s", w.Code, w.Body)
	}
	var n int
	if err := db.Pool.QueryRow(t.Context(), "SELECT count(*) FROM report_schedules").Scan(&n); err != nil || n != 2 {
		t.Errorf("應有 2 個排程，得到 %d %v", n, err)
	}
	s.want("u1", "POST", mine, `{"freq":"daily","clientRef":"x"}`, 400, fail(jsin.BadClientRef))
	if w := s.do("u1", "POST", mine, `{"freq":"daily"}`); strings.Contains(w.Body.String(), "inserted") {
		t.Errorf("沒有送 clientRef 時回應不變：%s", w.Body)
	}
}

// 對應 lineRetirement.test.ts：從備份還原的 LINE 排程保持停用，要明確選擇 Email 並啟用才會寄。
func TestRestoredLineSchedule(t *testing.T) {
	db := testdb.New(t)
	users(t, db)
	s := open(t, db, nil)
	schedule(t, db, "line", "u1", "daily")
	testdb.Exec(t, db, "UPDATE report_schedules SET notify_email = 0, notify_line = 1")
	one := mine + "/line"
	state := func() string { return row(t, db, "line", "enabled || ' ' || notify_email") }
	if w := s.do("u1", "GET", mine, ""); !strings.Contains(w.Body.String(), `"enabled":false,"notifyEmail":false`) || strings.Contains(w.Body.String(), "notifyLine") {
		t.Errorf("%s", w.Body)
	}
	if w := s.do("root", "PUT", batch, `{"freq":"daily","userIds":["u1"]}`); w.Code != 200 || state() != "1 0" {
		t.Errorf("批次設定不應打開 Email：%d %s", w.Code, state())
	}
	s.want("u1", "PUT", one, `{"enabled":true}`, 400, fail("請先啟用 Email 報表"))
	s.want("u1", "PUT", one, `{"notifyEmail":"false","enabled":true}`, 400, fail("notifyEmail 必須為布林值"))
	if w := s.do("u1", "PUT", one, `{"notifyEmail":true,"notifyLine":false}`); w.Code != 200 || state() != "0 1" {
		t.Errorf("補開 Email 時應先停用：%d %s", w.Code, state())
	}
	if w := s.do("u1", "PUT", one, `{"enabled":true}`); w.Code != 200 || state() != "1 1" {
		t.Errorf("%d %s", w.Code, state())
	}
}

// 對應 adminSafeUpdates.test.ts 的「legacy report-schedule 部分更新不誤停用他人」。
func TestBatchSettings(t *testing.T) {
	db := testdb.New(t)
	users(t, db)
	s := open(t, db, nil)
	s.want("root", "GET", batch, "", 200, `{"deprecated":true,"freq":"off","hour":9,"weekday":1,"dayOfMonth":1,"userIds":[],"lastRun":0,"lastRunText":"","lastSummary":""}`)
	s.want("root", "PUT", batch, `{"freq":"daily","userIds":["u2","nobody"," u1 ","u2"]}`, 200, `{"success":true,"freq":"daily","hour":9,"weekday":1,"dayOfMonth":1,"userIds":["u2","u1"]}`)
	state := func() string {
		return testdb.One[string](t, db, "SELECT string_agg(concat_ws(' ', user_id, freq, hour, weekday, day_of_month, minute, notify_email, enabled), ', ' ORDER BY user_id, freq) FROM report_schedules")
	}
	if got := state(); got != "u1 daily 9 1 1 0 1 1, u2 daily 9 1 1 0 1 1" {
		t.Errorf("建立的排程是 %s", got)
	}
	testdb.Exec(t, db, "UPDATE report_schedules SET enabled = 0 WHERE user_id = 'u2'")
	// 沒有提供 userIds 時只改時間，不啟用也不停用任何人。
	s.want("root", "PUT", batch, `{"hour":10}`, 200, `{"success":true,"freq":"daily","hour":10,"weekday":1,"dayOfMonth":1,"userIds":["u2","u1"]}`)
	if got := state(); got != "u1 daily 10 1 1 0 1 1, u2 daily 10 1 1 0 1 0" {
		t.Errorf("只改時間後是 %s", got)
	}
	s.want("root", "PUT", batch, `{"userIds":["u2"]}`, 200, `{"success":true,"freq":"daily","hour":10,"weekday":1,"dayOfMonth":1,"userIds":["u2"]}`)
	if got := state(); got != "u1 daily 10 1 1 0 1 0, u2 daily 10 1 1 0 1 1" {
		t.Errorf("只列出 u2 後是 %s", got)
	}
	// 關閉時只改設定，現有排程不動。
	s.want("root", "PUT", batch, `{"freq":"off","userIds":[]}`, 200, `{"success":true,"freq":"off","hour":10,"weekday":1,"dayOfMonth":1,"userIds":[]}`)
	if got := state(); got != "u1 daily 10 1 1 0 1 0, u2 daily 10 1 1 0 1 1" {
		t.Errorf("關閉後是 %s", got)
	}
	s.want("root", "PUT", batch, `{"hour":24}`, 400, fail("hour 必須為 0 ~ 23 的整數"))
	s.want("root", "PUT", batch, `壞`, 400, fail("請求內容必須為 JSON 物件"))
	// 舊資料超出範圍時，讀取時修正。
	testdb.Exec(t, db, `UPDATE system_settings SET report_schedule_freq = 'x', report_schedule_hour = 99, report_schedule_weekday = NULL, report_schedule_day_of_month = 0,
		report_schedule_user_ids = '壞', report_schedule_last_run = 1798000000000, report_schedule_last_summary = NULL`)
	s.want("root", "GET", batch, "", 200, `{"deprecated":true,"freq":"off","hour":23,"weekday":0,"dayOfMonth":1,"userIds":[],"lastRun":1798000000000,"lastRunText":"`+at+`","lastSummary":""}`)
}

// 同時啟用排程和關閉 Email，不能留下「啟用但不寄 Email」的排程。
func TestUpdatesTogether(t *testing.T) {
	for _, locked := range []bool{false, true} {
		t.Run(fmt.Sprintf("上鎖=%v", locked), func(t *testing.T) {
			s := crowd(t, locked)
			schedule(t, s.db, "d", "u1", "daily")
			testdb.Exec(t, s.db, "UPDATE report_schedules SET enabled = 0")
			s.send("report_schedules", func(i int) *http.Request {
				return s.request("u1", "PUT", mine+"/d", []string{`{"enabled":true}`, `{"notifyEmail":false}`}[i%2])
			})
			if broken := row(t, s.db, "d", "enabled || ' ' || notify_email") == "1 0"; broken == locked {
				t.Errorf("上鎖=%v 時留下啟用但不寄 Email 的排程：%v", locked, broken)
			}
		})
	}
}

// 兩位管理員同時改批次設定的不同欄位，不能互相蓋掉。
func TestBatchTogether(t *testing.T) {
	for _, locked := range []bool{false, true} {
		t.Run(fmt.Sprintf("上鎖=%v", locked), func(t *testing.T) {
			s := crowd(t, locked)
			s.send("system_settings", func(i int) *http.Request {
				return s.request("root", "PUT", batch, []string{`{"hour":3}`, `{"weekday":5}`}[i%2])
			})
			got := testdb.One[string](t, s.db, "SELECT report_schedule_hour || ' ' || report_schedule_weekday FROM system_settings")
			if (got == "3 5") != locked {
				t.Errorf("上鎖=%v 時設定是 %s", locked, got)
			}
		})
	}
}

// 20 個請求同時指定同一位使用者，只能建立一個排程；同時刪除只有一個成功。
func TestCreateAndDeleteTogether(t *testing.T) {
	s := crowd(t, true)
	s.send("system_settings", func(int) *http.Request {
		return s.request("root", "PUT", batch, `{"freq":"daily","userIds":["u1"]}`)
	})
	if n := testdb.One[int](t, s.db, "SELECT count(*) FROM report_schedules"); n != 1 {
		t.Fatalf("建立了 %d 個排程", n)
	}
	id := testdb.One[string](t, s.db, "SELECT id FROM report_schedules")
	got := testdb.Statuses(s.send("report_schedules", func(int) *http.Request { return s.request("u1", "DELETE", mine+"/"+id, "") }))
	if got[204] != 1 || got[404] != testdb.Workers-1 {
		t.Errorf("同時刪除得到 %v", got)
	}
}

// crowd 建立開滿連線的站台。locks 為 false 時擁有者鎖失去作用，用來做對照組。
func crowd(t *testing.T, locks bool) *site {
	t.Helper()
	const conns = testdb.Workers + 2
	db := testdb.NewSize(t, conns)
	users(t, db)
	if !locks {
		testdb.DisableLocks(t, db)
	}
	s := open(t, db, nil)
	testdb.Warm(t, s.Deps.Store, conns)
	return s
}

func (s *site) send(table string, request func(i int) *http.Request) []*httptest.ResponseRecorder {
	s.t.Helper()
	requests, responses := make([]*http.Request, testdb.Workers), make([]*httptest.ResponseRecorder, testdb.Workers)
	for i := range requests {
		requests[i], responses[i] = request(i), httptest.NewRecorder()
	}
	gated(s.t, s.db, table, func(i int) { s.Handler.ServeHTTP(responses[i], requests[i]) })
	return responses
}
