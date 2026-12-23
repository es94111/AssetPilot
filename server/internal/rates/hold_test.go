package rates_test

import (
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/store"
)

// hold 用另一條連線鎖住 sql 選到的資料列，讓請求全部停在寫入之前，順序才不會受電腦快慢影響。
// waiting 等到有 n 條連線在等鎖，release 放開資料列。
func hold(t *testing.T, s *store.Store, sql string) (waiting func(n int), release func()) {
	t.Helper()
	conn, err := pgx.ConnectConfig(t.Context(), s.Pool.Config().ConnConfig)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = conn.Close(t.Context()) })
	exec := func(sql string) {
		if _, err := conn.Exec(t.Context(), sql); err != nil {
			t.Fatal(err)
		}
	}
	exec("BEGIN")
	exec(sql + " FOR UPDATE")
	waiting = func(n int) {
		t.Helper()
		for deadline := time.Now().Add(20 * time.Second); ; time.Sleep(5 * time.Millisecond) {
			exec("SELECT pg_stat_clear_snapshot()") // 同一個交易裡預設只會看到第一次的結果
			var got int
			if err := conn.QueryRow(t.Context(), `SELECT count(*) FROM pg_stat_activity
				WHERE datname = current_database() AND wait_event_type = 'Lock'`).Scan(&got); err != nil {
				t.Fatal(err)
			}
			if got == n {
				return
			}
			if time.Now().After(deadline) {
				t.Fatalf("只有 %d 條連線在等鎖，應為 %d 條", got, n)
			}
		}
	}
	return waiting, func() { exec("COMMIT") }
}
