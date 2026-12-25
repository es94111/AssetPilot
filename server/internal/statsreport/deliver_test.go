package statsreport_test

import (
	"context"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const (
	at        = "2026-12-23T04:26:40.000Z"
	completed = `{"status":"completed","sent":1,"failed":0,"skipped":0,"provider":"resend","channels":["Email 成功(resend)"],"reason":""}`
	running   = `{"status":"already_running","sent":0,"failed":0,"skipped":0,"reason":"此排程已有任務進行中"}`
)

func TestRunNow(t *testing.T) {
	db := testdb.New(t)
	users(t, db)
	s := open(t, db, nil)
	schedule(t, db, "d", "u1", "daily")
	run := admins + "/d/run-now"
	s.want("root", "POST", admins+"/missing/run-now", "", 404, fail("排程不存在"))
	s.want("root", "POST", run, "", 200, completed)
	letters := s.sent()
	if len(letters) != 1 || letters[0].To[0] != "u1@example.test" || letters[0].Subject != "12/22（二）的收支整理好了｜每日收支報表" || !strings.HasPrefix(letters[0].HTML, "<!doctype html>") {
		t.Fatalf("寄出 %.300v", letters)
	}
	if got, want := row(t, db, "d", "last_run || ' ' || updated_at || ' ' || last_summary"),
		"1798000000000 1798000000000 "+at+" 管理員手動：Email 成功(resend)（完成於 "+at+"）"; got != want {
		t.Errorf("資料庫是 %s\n應為 %s", got, want)
	}
	// 手動執行不看今天是否已經寄過。
	s.ms.Add(1000)
	s.want("root", "POST", run, "", 200, completed)

	// 不寄信的情況。除了 Email 無效，都不更新 last_run，條件恢復後當天仍會寄出。
	s.sent()
	for _, c := range []struct{ name, change, body, summary string }{
		{"帳號停用", "UPDATE users SET is_active = 0 WHERE id = 'u1'",
			`{"status":"skipped","sent":0,"failed":0,"skipped":1,"reason":"使用者帳號已停用"}`, "使用者帳號已停用，略過寄送"},
		{"Email 無效", "UPDATE users SET is_active = 1, email = 'a b@example.test' WHERE id = 'u1'",
			`{"status":"invalid_email","sent":0,"failed":1,"skipped":0,"reason":"Email 格式錯誤或未設定"}`, "Email 格式錯誤或未設定"},
		{"離開帳本", "UPDATE report_schedules SET ledger_id = 'gone'; UPDATE users SET email = 'u1@example.test' WHERE id = 'u1'",
			`{"status":"unauthorized","sent":0,"failed":0,"skipped":1,"reason":"已失去此帳本權限，略過寄送（請重新選擇帳本或移除排程）"}`, "已失去此帳本權限，略過寄送（請重新選擇帳本或移除排程）"},
		{"沒有主人", "UPDATE report_schedules SET user_id = 'nobody'",
			`{"status":"user_not_found","sent":0,"failed":0,"skipped":1,"reason":"使用者不存在"}`, "使用者不存在"},
	} {
		for _, sql := range strings.Split(c.change, "; ") {
			testdb.Exec(t, db, sql)
		}
		testdb.Exec(t, db, "UPDATE report_schedules SET last_run = 7")
		s.want("root", "POST", run, "", 200, c.body)
		if got := row(t, db, "d", "last_summary"); !strings.HasSuffix(got, " 管理員手動："+c.summary) {
			t.Errorf("%s 的摘要是 %s", c.name, got)
		}
		if got := row(t, db, "d", "last_run"); (got != "7") != (c.name == "Email 無效") {
			t.Errorf("%s 之後 last_run 是 %s", c.name, got)
		}
	}
	testdb.Exec(t, db, "UPDATE report_schedules SET enabled = 0")
	s.want("root", "POST", run, "", 200, `{"status":"disabled","sent":0,"failed":0,"skipped":0,"reason":"排程已停用"}`)
	if n := len(s.sent()); n != 0 {
		t.Errorf("不該寄信卻寄了 %d 封", n)
	}
}

func TestRunNowWithoutMail(t *testing.T) {
	db := testdb.New(t)
	users(t, db)
	s := open(t, db, map[string]string{"EMAIL_PROVIDER_PRIMARY": ""})
	schedule(t, db, "d", "u1", "daily")
	s.want("root", "POST", admins+"/d/run-now", "", 503,
		`{"status":"no_email_service","sent":0,"failed":1,"skipped":0,"reason":"寄信服務未設定","error":"寄信服務未設定（請設定 EMAIL_PROVIDER_PRIMARY 環境變數）"}`)
	if got := row(t, db, "d", "last_run || last_summary"); got != "0"+at+" 管理員手動：寄信服務未設定（請設定 EMAIL_PROVIDER_PRIMARY 環境變數）" {
		t.Errorf("資料庫是 %s", got)
	}
}

// 寄信失敗也算執行過，不會一直重試。月報每個月每本帳本只寄成功一次，失敗時可以手動再寄。
func TestFailedAndMonthly(t *testing.T) {
	db := testdb.New(t)
	users(t, db)
	s := open(t, db, nil)
	schedule(t, db, "m", "u1", "monthly")
	schedule(t, db, "again", "u1", "monthly")
	s.mail = func(*http.Request) (*http.Response, error) { return reply(403, `{"message":"被拒絕"}`), nil }
	s.want("root", "POST", admins+"/m/run-now", "", 200,
		`{"status":"failed","sent":0,"failed":1,"skipped":0,"provider":null,"channels":["Email 失敗：被拒絕"],"reason":"被拒絕"}`)
	if got, want := row(t, db, "m", "last_run || ' ' || last_summary"), "1798000000000 "+at+" 管理員手動：Email 失敗：被拒絕（完成於 "+at+"） | 錯誤：被拒絕"; got != want {
		t.Errorf("資料庫是 %s\n應為 %s", got, want)
	}
	if got := testdb.One[string](t, db, "SELECT concat_ws('|', user_id, ledger_id, year_month, schedule_id, sent_at_utc, send_status, error_message) FROM monthly_report_send_log"); got !=
		"u1|personal:u1|2026-12|m|"+at+"|failed|被拒絕" {
		t.Errorf("月報紀錄是 %s", got)
	}
	s.mail = nil
	s.want("root", "POST", admins+"/again/run-now", "", 200, completed)
	if got := testdb.One[string](t, db, "SELECT concat_ws('|', schedule_id, send_status, error_message) FROM monthly_report_send_log"); got != "again|success|" {
		t.Errorf("失敗後再寄成功的紀錄是 %s", got)
	}
	for _, id := range []string{"m", "again"} {
		s.sent()
		s.want("root", "POST", admins+"/"+id+"/run-now", "", 200, `{"status":"skipped","sent":0,"failed":0,"skipped":1,"reason":"本月份已寄送過"}`)
		if got := row(t, db, id, "last_summary"); got != at+" 管理員手動：本月份已寄送過（dedup skip）" || len(s.sent()) != 0 {
			t.Errorf("%s 的摘要是 %s", id, got)
		}
	}
	s.ms.Add(31 * 24 * time.Hour.Milliseconds())
	if err := s.Deps.Store.Pool.Ping(t.Context()); err != nil {
		t.Fatal(err)
	}
	if r, err := s.service().RunNow(t.Context(), "again", "測試"); err != nil || r.Status != "completed" {
		t.Errorf("下個月應再寄出：%+v %v", r, err)
	}
	if letters := s.sent(); len(letters) != 1 || letters[0].Subject != "2026 年 12 月的收支整理好了｜每月收支報表" {
		t.Errorf("寄出 %.200v", letters)
	}
}

// 收件人在寄信前一刻離開共用帳本，就不能再收到帳本資料。
func TestSharedLedgerAccess(t *testing.T) {
	db := testdb.New(t)
	users(t, db)
	s := open(t, db, nil)
	shared(t, db)
	schedule(t, db, "d", "u1", "daily")
	testdb.Exec(t, db, "UPDATE report_schedules SET ledger_id = 'team'")
	testdb.Exec(t, db, `INSERT INTO transactions (id, user_id, type, amount, date, note, exclude_from_stats, created_at) VALUES ('t', 'team-data', 'expense', 4321, '2026-12-22', '共用帳本的支出', 0, 1)`)
	s.want("root", "POST", admins+"/d/run-now", "", 200, completed)
	if letters := s.sent(); len(letters) != 1 || !strings.Contains(letters[0].HTML, "共用帳本的支出") || !strings.Contains(letters[0].HTML, "−4,321") ||
		!strings.Contains(letters[0].HTML, "家用") || !strings.HasSuffix(letters[0].Subject, "｜每日收支報表（家用）") {
		t.Error("應寄出共用帳本的資料")
	}
	testdb.Exec(t, db, "UPDATE ledger_members SET role = 'viewer' WHERE user_id = 'u1' AND ledger_id = 'team'")
	s.want("root", "POST", admins+"/d/run-now", "", 200, `{"status":"unauthorized","sent":0,"failed":0,"skipped":1,"reason":"此帳本為唯讀，檢視者不接收寄送"}`)
	testdb.Exec(t, db, "UPDATE ledger_members SET role = 'editor' WHERE user_id = 'u1' AND ledger_id = 'team'")
	// 領取之後才被移出帳本。
	testdb.Exec(t, db, `CREATE FUNCTION leave() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN DELETE FROM ledger_members WHERE user_id = 'u1' AND ledger_id = 'team'; RETURN NEW; END $$`)
	testdb.Exec(t, db, `CREATE TRIGGER leave AFTER UPDATE ON report_schedules FOR EACH ROW WHEN (NEW.last_summary LIKE '%：寄送中') EXECUTE FUNCTION leave()`)
	const denied = "已失去此帳本權限，略過寄送（請重新選擇帳本或移除排程）"
	s.want("root", "POST", admins+"/d/run-now", "", 200,
		`{"status":"failed","sent":0,"failed":1,"skipped":0,"provider":null,"channels":["Email 略過：`+denied+`"],"reason":"`+denied+`"}`)
	if n := len(s.sent()); n != 0 {
		t.Errorf("離開帳本後仍寄了 %d 封", n)
	}
}

// 寄信途中，另一個程式的手動執行和到期檢查都不能再寄一次。
// 寄到一半中斷時，當天不再自動寄出，五分鐘後可以手動重寄。
func TestInterruptedDelivery(t *testing.T) {
	db := testdb.New(t)
	users(t, db)
	first, second := open(t, db, nil), open(t, db, nil)
	schedule(t, db, "d", "u1", "daily")
	entered, release := make(chan struct{}), make(chan struct{})
	first.mail = func(*http.Request) (*http.Response, error) {
		close(entered)
		<-release
		return reply(200, `{"id":"m1"}`), nil
	}
	finished := make(chan *httptest.ResponseRecorder)
	go func() { finished <- first.do("root", "POST", admins+"/d/run-now", "") }()
	<-entered
	if got := row(t, db, "d", "last_run || ' ' || last_summary"); got != "1798000000000 "+at+" 管理員手動：寄送中" {
		t.Errorf("寄信前應先寫好領取紀錄：%s", got)
	}
	second.want("root", "POST", admins+"/d/run-now", "", 200, running)
	second.service().RunDue("u1", "Asia/Taipei")
	second.Deps.Tasks.Wait()
	// 第一個程式一直沒有寫回結果，等於中途中斷。
	second.ms.Add(5*time.Minute.Milliseconds() - 1)
	second.want("root", "POST", admins+"/d/run-now", "", 200, running)
	second.service().RunDue("u1", "Asia/Taipei")
	second.Deps.Tasks.Wait()
	if n := len(second.sent()); n != 0 {
		t.Fatalf("重複寄出 %d 封", n)
	}
	second.ms.Add(1)
	second.want("root", "POST", admins+"/d/run-now", "", 200, completed)
	close(release)
	if w := <-finished; w.Code != 200 || len(first.sent()) != 1 || len(second.sent()) != 1 {
		t.Errorf("%d %s", w.Code, w.Body)
	}
}

// 兩個程式各收到 10 個執行同一份報表的請求，只能寄出一封。
func TestDeliveredOnce(t *testing.T) {
	for _, freq := range []string{"daily", "monthly", "monthly/舊結構"} {
		for _, locked := range []bool{false, true} {
			t.Run(fmt.Sprintf("%s/上鎖=%v", freq, locked), func(t *testing.T) {
				db := testdb.NewSize(t, testdb.Workers+2)
				freq, legacy := strings.CutSuffix(freq, "/舊結構")
				if legacy || testdb.Legacy() { // 沒有不重複的索引
					db, legacy = testdb.NewLegacy(t, testdb.Workers+2), true
				}
				users(t, db)
				if !locked {
					testdb.DisableLocks(t, db)
				}
				sites := []*site{open(t, db, nil), open(t, db, nil)}
				schedule(t, db, "d", "u1", freq)
				testdb.Warm(t, db, testdb.Workers+2)
				statuses := make([]string, testdb.Workers)
				gated(t, db, "report_schedules", func(i int) {
					r, err := sites[i%2].service().RunNow(t.Context(), "d", "測試")
					if err != nil {
						t.Error(err)
					}
					statuses[i] = r.Status
				})
				count := map[string]int{}
				for _, v := range statuses {
					count[v]++
				}
				letters := len(sites[0].sent()) + len(sites[1].sent())
				if letters != count["completed"] {
					t.Errorf("寄出 %d 封，結果是 %v", letters, count)
				}
				// 全新的結構另有唯一索引，月報不上鎖也只寄一次，所以不當作對照組。
				if once := letters == 1; once != (locked || freq == "monthly" && !legacy) {
					t.Errorf("上鎖=%v 時寄出 %d 封：%v", locked, letters, count)
				}
			})
		}
	}
}

func TestRunDue(t *testing.T) {
	db := testdb.New(t)
	users(t, db)
	s := open(t, db, nil)
	schedule(t, db, "daily", "u1", "daily")
	schedule(t, db, "weekly", "u1", "weekly") // 星期三
	schedule(t, db, "later", "u1", "daily")
	schedule(t, db, "off", "u1", "daily")
	schedule(t, db, "other", "u2", "daily")
	testdb.Exec(t, db, "UPDATE report_schedules SET hour = 13 WHERE id = 'later'")
	testdb.Exec(t, db, "UPDATE report_schedules SET enabled = 0 WHERE id = 'off'")
	due := func(zone string) int {
		t.Helper()
		s.service().RunDue("u1", zone)
		s.Deps.Tasks.Wait()
		return len(s.sent())
	}
	if n := due("Asia/Taipei"); n != 2 {
		t.Fatalf("應寄出日報和週報，寄了 %d 封\n%s", n, s.logs.String())
	}
	if got := row(t, db, "daily", "last_summary"); !strings.HasPrefix(got, at+" 使用者操作：Email 成功(resend)") {
		t.Errorf("摘要是 %s", got)
	}
	testdb.Exec(t, db, "UPDATE report_schedules SET last_run = 0")
	s.ms.Add(29_999)
	if n := due("Asia/Taipei"); n != 0 {
		t.Errorf("30 秒內不應再檢查，寄了 %d 封", n)
	}
	s.ms.Add(1)
	if n := due("Asia/Taipei"); n != 2 {
		t.Errorf("30 秒後應再檢查，寄了 %d 封", n)
	}
	s.ms.Add(time.Hour.Milliseconds())
	if n := due("Asia/Taipei"); n != 1 {
		t.Errorf("13:00 之後應只寄出 later，寄了 %d 封", n)
	}
	s.ms.Add(20 * time.Hour.Milliseconds()) // 隔天 9:26，星期四
	if n := due("Asia/Taipei"); n != 1 {
		t.Errorf("隔天應只寄出 daily，寄了 %d 封", n)
	}
	// 檢查失敗只留下紀錄，而且下一個請求馬上再試。
	s.ms.Add(24 * time.Hour.Milliseconds())
	if n := due("not/a-zone"); n != 0 || !strings.Contains(s.logs.String(), "背景工作失敗") {
		t.Errorf("寄了 %d 封", n)
	}
	if n := due("Asia/Taipei"); n == 0 {
		t.Error("失敗後的下一個請求應再檢查")
	}
}

// 沒有人打開網站也要準時寄：背景排程檢查所有人，各自用自己的時區。
func TestRunAll(t *testing.T) {
	db := testdb.New(t)
	users(t, db)
	s := open(t, db, nil)
	schedule(t, db, "daily", "u1", "daily")
	schedule(t, db, "weekly", "u1", "weekly") // 星期三
	schedule(t, db, "other", "u2", "daily")
	schedule(t, db, "off", "u2", "weekly")
	testdb.Exec(t, db, "UPDATE report_schedules SET enabled = 0 WHERE id = 'off'")
	all := func() int {
		t.Helper()
		if err := s.service().RunAll(t.Context()); err != nil {
			t.Error(err)
		}
		return len(s.sent())
	}
	testdb.Exec(t, db, "UPDATE users SET timezone = 'America/New_York' WHERE id = 'u2'") // 那裡還是前一天晚上，時間早就過了
	testdb.Exec(t, db, "UPDATE report_schedules SET hour = 23, minute = 59 WHERE id = 'other'")
	if n := all(); n != 2 {
		t.Fatalf("u1 的兩份到期，寄了 %d 封\n%s", n, s.logs.String())
	}
	if got := row(t, db, "daily", "last_summary"); !strings.HasPrefix(got, at+" 定時：Email 成功(resend)") {
		t.Errorf("摘要是 %s", got)
	}
	if n := all(); n != 0 {
		t.Errorf("同一天又寄了 %d 封", n)
	}
	testdb.Exec(t, db, "UPDATE users SET timezone = 'Asia/Taipei' WHERE id = 'u2'")
	testdb.Exec(t, db, "UPDATE report_schedules SET hour = 0, minute = 0 WHERE id = 'other'")
	testdb.Exec(t, db, "UPDATE users SET is_active = 0 WHERE id = 'u2'")
	if n := all(); n != 0 {
		t.Errorf("停用的帳號收到 %d 封", n)
	}
	testdb.Exec(t, db, "UPDATE users SET is_active = 1, timezone = 'not/a-zone' WHERE id = 'u2'")
	if n := all(); n != 0 || !strings.Contains(s.logs.String(), "排程報表執行失敗") {
		t.Errorf("時區無效的不能寄，也不能讓別人的停下來，寄了 %d 封", n)
	}

	// 收件信箱不對時留下原因，但不會每分鐘改寫。恢復後過一陣子會補寄。
	testdb.Exec(t, db, "UPDATE users SET timezone = 'Asia/Taipei', email = 'x' WHERE id = 'u2'")
	testdb.Exec(t, db, "INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, is_shared, created_at) VALUES ('gone', '別人的', 'u1', 'gone-data', 1, 1)")
	testdb.Exec(t, db, "UPDATE report_schedules SET ledger_id = 'gone' WHERE id = 'other'")
	if n := all(); n != 0 || !strings.Contains(row(t, db, "other", "last_summary"), "已失去此帳本權限") {
		t.Errorf("寄了 %d 封，摘要是 %s", n, row(t, db, "other", "last_summary"))
	}
	testdb.Exec(t, db, "UPDATE report_schedules SET last_summary = '' WHERE id = 'other'")
	s.ms.Add(time.Minute.Milliseconds())
	if all(); row(t, db, "other", "last_summary") != "" {
		t.Error("不能寄的排程不該每分鐘都再試")
	}
	testdb.Exec(t, db, "UPDATE users SET email = 'u2@example.com' WHERE id = 'u2'")
	testdb.Exec(t, db, "UPDATE report_schedules SET ledger_id = '' WHERE id = 'other'")
	s.ms.Add(10 * time.Minute.Milliseconds())
	if n := all(); n != 1 {
		t.Errorf("恢復後應補寄 1 封，寄了 %d 封\n%s", n, s.logs.String())
	}
}

// 背景排程、另一個執行個體與使用者的請求同時檢查，每一份還是只寄一次。
func TestRunAllTogether(t *testing.T) {
	db := testdb.NewSize(t, testdb.Workers+2)
	users(t, db)
	sites := []*site{open(t, db, nil), open(t, db, nil)}
	schedule(t, db, "daily", "u1", "daily")
	schedule(t, db, "other", "u2", "daily")
	testdb.Together(testdb.Workers, func(i int) {
		if i%3 == 0 {
			sites[i%2].service().RunDue("u1", "Asia/Taipei")
		} else if err := sites[i%2].service().RunAll(t.Context()); err != nil {
			t.Error(err)
		}
	})
	for _, s := range sites {
		s.Deps.Tasks.Wait()
	}
	if n := len(sites[0].sent()) + len(sites[1].sent()); n != 2 {
		t.Errorf("兩份寄了 %d 封", n)
	}
}

// 帳本刪到一半、還沒提交時，背景排程正好要寄這本帳的月報：不寄，也不留下寄送紀錄。
func TestLedgerDeletedWhileClaiming(t *testing.T) {
	db := testdb.New(t)
	users(t, db)
	s := open(t, db, nil)
	shared(t, db)
	schedule(t, db, "m", "u1", "monthly")
	testdb.Exec(t, db, "UPDATE report_schedules SET ledger_id = 'team'")
	deleting, err := db.Pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = deleting.Rollback(context.WithoutCancel(t.Context())) }()
	for _, sql := range []string{"DELETE FROM financial_ledgers WHERE id = 'team'", "DELETE FROM report_schedules WHERE ledger_id = 'team'"} {
		if _, err := deleting.Exec(t.Context(), sql); err != nil {
			t.Fatal(err)
		}
	}
	done := make(chan error, 1)
	go func() { done <- s.service().RunAll(t.Context()) }()
	for i := 0; testdb.Waiting(t, db) == 0; i++ {
		if i == 1000 {
			t.Fatal("沒有走到等鎖的地方")
		}
		time.Sleep(10 * time.Millisecond)
	}
	if err := deleting.Commit(t.Context()); err != nil {
		t.Fatal(err)
	}
	if err := <-done; err != nil || strings.Contains(s.logs.String(), "level=ERROR") {
		t.Errorf("%v %s", err, s.logs.String())
	}
	if n := testdb.One[int](t, db, "SELECT count(*) FROM monthly_report_send_log"); n != 0 || len(s.sent()) != 0 {
		t.Errorf("留下 %d 筆寄送紀錄", n)
	}
}
