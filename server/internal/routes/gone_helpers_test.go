package routes_test

import (
	"context"
	"fmt"
	"net/http"
	"net/http/httptest"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 共用帳本在請求處理到一半時被刪除，不能留下沒有帳本的資料。資料表用 user_id 記擁有者，沒有外鍵可以擋，
// 每一個寫入都要先經過 store.LockOwner、store.HoldOwner 或 store.HoldLedger。

// goneGate 是測試用觸發器裡的諮詢鎖。拿著它時，刪除帳本會做完每一步，停在提交以前。
const goneGate = 71001

type goneSite struct {
	*isoSite
	n int
}

func goneNew(t *testing.T) *goneSite {
	t.Helper()
	v := &goneSite{isoSite: isoNew(t)}
	testdb.Exec(t, v.s, fmt.Sprintf(`CREATE FUNCTION public.test_gate() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN PERFORM pg_advisory_xact_lock_shared(%d); RETURN NULL; END'`, goneGate))
	testdb.Exec(t, v.s, "CREATE TRIGGER test_gate AFTER DELETE ON financial_ledgers FOR EACH ROW EXECUTE FUNCTION public.test_gate()")
	return v
}

// ledger 新增乙的一本共用帳本，會記下帳本的表都有資料。回傳資料擁有者。
func (v *goneSite) ledger() string {
	v.t.Helper()
	v.n++
	owner := fmt.Sprintf("ledger-data:%dshared", v.n)
	isoFill(v.t, v.s, owner, "yi")
	isoPhoto(v.t, v.photos, owner)
	testdb.Exec(v.t, v.s, "DELETE FROM login_attempt_logs WHERE user_id = $1", owner) // 帳本不會登入
	// 這兩張不在 isoFill 的共用帳本裡，但照片與設定可能會用帳本的擁有者寫入。
	for _, table := range []string{"user_photo_keys", "user_settings"} {
		testdb.Exec(v.t, v.s, fmt.Sprintf(`INSERT INTO %[1]s SELECT (jsonb_populate_record(k, jsonb_build_object('user_id', $1::text))).* FROM %[1]s k WHERE user_id = 'yi'`, table), owner)
	}
	// 報表排程與寄送紀錄屬於使用者，只是記著帳本。
	for _, table := range []string{"report_schedules", "monthly_report_send_log", "line_expense_reminders"} {
		testdb.Exec(v.t, v.s, "UPDATE "+table+" SET user_id = 'yi' WHERE ledger_id = $1", isoLedger(owner))
	}
	// user_id 有外鍵指到使用者的表，不可能有帳本的資料。isoFill 填資料時關掉了外鍵，這裡拿掉。
	for _, table := range v.usersOnly() {
		testdb.Exec(v.t, v.s, "DELETE FROM "+table+" WHERE user_id = $1", owner)
	}
	return owner
}

// usersOnly 是 user_id 一定要是使用者的表，由資料庫的外鍵判斷，新舊結構不同。
func (v *goneSite) usersOnly() []string {
	v.t.Helper()
	return testdb.One[[]string](v.t, v.s, `SELECT array_agg(c.conrelid::regclass::text ORDER BY 1) FROM pg_constraint c
		JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = c.conkey[1]
		WHERE c.contype = 'f' AND c.confrelid = 'users'::regclass AND a.attname = 'user_id' AND c.conrelid <> 'ledger_members'::regclass`)
}

// everything 讀出每一張表的每一列。
func (v *goneSite) everything() []string {
	v.t.Helper()
	var parts []string
	for _, columns := range isoColumns(v.t, v.s) {
		parts = append(parts, fmt.Sprintf("SELECT '%[1]s ' || to_jsonb(x)::text AS line FROM %[1]s x", columns[0].Table))
	}
	rows, err := v.s.Pool.Query(v.t.Context(), "SELECT line FROM ("+strings.Join(parts, " UNION ALL ")+") all_rows ORDER BY line")
	if err != nil {
		v.t.Fatal(err)
	}
	lines, err := pgx.CollectRows(rows, pgx.RowTo[string])
	if err != nil {
		v.t.Fatal(err)
	}
	return lines
}

// leftovers 是提到這本帳本或資料擁有者的列。操作的人自己的稽核會留著。
func (v *goneSite) leftovers(owner string) []string {
	v.t.Helper()
	return slices.DeleteFunc(v.everything(), func(line string) bool {
		return !strings.Contains(line, owner) || strings.HasPrefix(line, "data_operation_audit_log ") && strings.Contains(line, `"user_id": "yi"`)
	})
}

func (v *goneSite) deletion(owner string) *http.Request {
	v.t.Helper()
	return v.Request("yi", "DELETE", "/api/ledgers/"+isoLedger(owner), map[string]string{"confirmName": "financial_ledgers-name-" + owner})
}

// start 在背景執行 fn，做完時關閉回傳的頻道。
func start(fn func()) <-chan struct{} {
	done := make(chan struct{})
	go func() { defer close(done); fn() }()
	return done
}

// blocked 等到有 n 條連線卡在鎖上，或 done 已經做完。回傳是不是卡住了。
func (v *goneSite) blocked(n int, done <-chan struct{}) bool {
	v.t.Helper()
	for range 6000 { // 條件成立就結束，上限只在電腦非常忙的時候有差
		select {
		case <-done:
			return false
		default:
		}
		if testdb.Waiting(v.t, v.s) >= n {
			return true
		}
		time.Sleep(5 * time.Millisecond)
	}
	v.t.Fatal("沒有走到等鎖的地方")
	return false
}

// during 在刪除已經做完、還沒提交的時候執行 fn，fn 看得到的還是刪除前的資料。回傳刪除的回應。
func (v *goneSite) during(owner string, fn func()) *httptest.ResponseRecorder {
	v.t.Helper()
	hold, err := v.s.Pool.Begin(v.t.Context())
	if err != nil {
		v.t.Fatal(err)
	}
	defer func() { _ = hold.Rollback(context.WithoutCancel(v.t.Context())) }()
	if _, err := hold.Exec(v.t.Context(), "SELECT pg_advisory_xact_lock($1)", goneGate); err != nil {
		v.t.Fatal(err)
	}
	w, r := httptest.NewRecorder(), v.deletion(owner)
	deleted := start(func() { v.Handler.ServeHTTP(w, r) })
	if !v.blocked(1, deleted) {
		v.t.Fatalf("刪除沒有走到最後：%d %s", w.Code, w.Body)
	}
	finished := start(fn)
	v.blocked(2, finished)
	if err := hold.Commit(v.t.Context()); err != nil {
		v.t.Fatal(err)
	}
	<-finished
	<-deleted
	return w
}
