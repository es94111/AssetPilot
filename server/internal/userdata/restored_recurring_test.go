package userdata_test

import (
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testapp"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 還原備份之後，到期的固定收支要在下一次看畫面時入帳，帳戶已刪除的要停下來提醒。
// 帳本裡已有比較新的固定收支時，還原舊的不會改變最大的更新時間，所以也要看筆數。
func TestRestoredRecurringRunsToday(t *testing.T) {
	s := testdb.New(t)
	testapp.User(t, s, "jia", "")
	a := testapp.New(t, s, testapp.Options{Env: map[string]string{"ASSETPILOT_GO_JOBS": "recurring"}})
	testdb.Exec(t, s, `INSERT INTO recurring (id, user_id, type, amount, frequency, start_date, is_active, needs_attention, updated_at)
		VALUES ('newer', 'jia', 'expense', 1, 'yearly', '2030-01-01', 1, 0, 1790000000000)`)
	view := func() {
		t.Helper()
		if w := a.Do("jia", "GET", "/api/transactions", nil); w.Code != 200 {
			t.Fatal(w.Code, w.Body)
		}
	}
	view()
	if code, got := restore(t, a, "jia", "", makeZip(t, entry{"manifest.json", manifest}, entry{"data/recurring.json", `[
		{"id":"due","type":"expense","amount":1,"frequency":"yearly","start_date":"2026-12-01","is_active":1,"updated_at":1780000000000},
		{"id":"stop","type":"expense","amount":1,"frequency":"yearly","start_date":"2026-12-01","is_active":1,"updated_at":1780000000000,"account_id":"gone"}]`})); code != 200 {
		t.Fatal(code, got)
	}
	view()
	if n := testdb.One[int](t, s, "SELECT count(*) FROM transactions WHERE source_recurring_id = 'due'"); n != 1 {
		t.Errorf("還原的固定收支已經到期，看畫面之後入帳 %d 筆，應為 1", n)
	}
	if n := testdb.One[int](t, s, "SELECT needs_attention FROM recurring WHERE id = 'stop'"); n != 1 {
		t.Error("帳戶已刪除的固定收支沒有停下提醒")
	}
}
