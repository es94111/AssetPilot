package recurring_test

import (
	"context"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/testapp"
	"github.com/es94111/AssetPilot/server/internal/testdb"
	"github.com/es94111/AssetPilot/server/internal/transactions"
)

// 匯入與還原會拿著帳本的寫入鎖好幾秒。只是看畫面的請求不用等，就算剛好有到期的固定收支也一樣，
// 等寫完之後的請求再補記。個人帳本與共用帳本都要成立。
func TestReadingDoesNotWaitForImport(t *testing.T) {
	for name, owner := range map[string]string{"個人帳本": "u", "共用帳本": "ledger-data:l"} {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			s := testdb.New(t)
			testapp.User(t, s, "u", "")
			testdb.Exec(t, s, "INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, is_shared, created_at, updated_at) VALUES ('l', '家', 'u', 'ledger-data:l', 1, 0, 0)")
			testdb.Exec(t, s, "INSERT INTO ledger_members (ledger_id, user_id, role) VALUES ('l', 'u', 'owner')")
			a := testapp.New(t, s, testapp.Options{Env: map[string]string{"ASSETPILOT_GO_JOBS": "recurring"}})
			var headers []string
			if owner != "u" {
				headers = []string{"X-Ledger-Id", "l"}
			}
			get := func(url string) int { return a.Do("u", "GET", url, nil, headers...).Code }
			if code := get("/api/transactions"); code != 200 {
				t.Fatal(code)
			}
			testdb.Exec(t, s, `INSERT INTO recurring (id, user_id, type, amount, frequency, start_date, is_active, needs_attention, updated_at) VALUES ('r', $1, 'expense', 1, 'monthly', '2026-12-01', 1, 0, 5)`, owner)

			locked, release, finished := make(chan struct{}), make(chan struct{}), make(chan error, 1)
			go func() {
				finished <- s.InTx(context.WithoutCancel(t.Context()), func(tx pgx.Tx) error {
					err := transactions.Lock(t.Context(), tx, owner)
					close(locked)
					<-release
					return err
				})
			}()
			<-locked
			start := time.Now()
			testdb.Together(6, func(i int) { // 開一個畫面會同時送出好幾個請求
				if code := get([]string{"/api/transactions", "/api/accounts", "/api/dashboard"}[i%3]); code != 200 {
					t.Errorf("得到 %d", code)
				}
			})
			if took := time.Since(start); took > 3*time.Second {
				t.Errorf("匯入期間看畫面等了 %v", took.Round(100*time.Millisecond))
			}
			close(release)
			if err := <-finished; err != nil {
				t.Fatal(err)
			}
			for deadline := time.Now().Add(20 * time.Second); testdb.One[int](t, s, "SELECT count(*) FROM transactions WHERE user_id = $1", owner) == 0; time.Sleep(200 * time.Millisecond) {
				if get("/api/transactions"); time.Now().After(deadline) {
					t.Fatal("匯入結束之後沒有補記")
				}
			}
			if n := testdb.One[int](t, s, "SELECT count(*) FROM transactions"); n != 1 {
				t.Errorf("補記了 %d 筆", n)
			}
		})
	}
}
