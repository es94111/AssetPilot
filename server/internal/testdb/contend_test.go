package testdb

import (
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/store"
)

// 每人限一個帳戶：先數、再新增。不上鎖時 20 個請求都會數到 0。
func createOnce(s *store.Store) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		status := http.StatusCreated
		err := s.InTx(r.Context(), func(tx pgx.Tx) error {
			if err := store.LockOwner(r.Context(), tx, "accounts", "u1"); err != nil {
				return err
			}
			var n int
			if err := tx.QueryRow(r.Context(), "SELECT count(*) FROM accounts WHERE user_id = 'u1'").Scan(&n); err != nil {
				return err
			}
			if n > 0 {
				status = http.StatusConflict
				return nil
			}
			_, err := tx.Exec(r.Context(), "INSERT INTO accounts (id, user_id, name) VALUES ($1, 'u1', $2)", ids.New(), r.URL.Path)
			return err
		})
		if err != nil {
			status = http.StatusInternalServerError
		}
		w.WriteHeader(status)
	})
}

func TestLockCases(t *testing.T) {
	LockCases(t, []string{"accounts"}, func(t *testing.T, s *store.Store, locked bool) {
		responses := Contend(t, s, createOnce(s), func(int) *http.Request {
			return httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/api/accounts", nil)
		})
		got, saved := Statuses(responses), One[int](t, s, "SELECT count(*) FROM accounts")
		t.Logf("上鎖=%v：%v，存了 %d 筆", locked, got, saved)
		if got[http.StatusCreated] != saved || got[http.StatusCreated]+got[http.StatusConflict] != Workers {
			t.Fatalf("回應 %v 和資料庫的 %d 筆不符", got, saved)
		}
		if locked && saved != 1 {
			t.Error("上鎖後應只新增 1 筆")
		}
		if !locked && saved < 2 {
			t.Error("對照組沒有重現重複新增，這個測試抓不到問題")
		}
	})
}
