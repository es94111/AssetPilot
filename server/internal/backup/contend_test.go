package backup

import (
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 20 個人同時還原，只有一個能進行，其他立刻被拒絕。對照組拿掉還原鎖，全部都會排隊執行。
func TestOneRestoreAtATime(t *testing.T) {
	for _, locked := range []bool{false, true} {
		t.Run(fmt.Sprintf("上鎖=%t", locked), func(t *testing.T) {
			db := testdb.NewSize(t, testdb.Workers+2) // 多一條給擋住還原的交易，一條給檢查進度的查詢
			prepareNote(t, db)
			h := newSite(t, db, nil)
			sql := []byte(backupHeader + "\nBEGIN;\nDROP TABLE IF EXISTS \"fixture\" CASCADE;\nCREATE TABLE \"fixture\" (\"note\" text);\n" +
				"INSERT INTO \"fixture\" (\"note\") VALUES ('restored');\nCOMMIT;\n")
			if !locked {
				testdb.Exec(t, db, `CREATE FUNCTION public.pg_try_advisory_xact_lock(bigint) RETURNS boolean LANGUAGE sql AS 'SELECT true'`)
				testdb.Exec(t, db, `ALTER DATABASE `+ident(testdb.One[string](t, db, "SELECT current_database()"))+` SET search_path = public, pg_catalog`)
				db.Pool.Reset()
			}
			testdb.Warm(t, db, testdb.Workers+2)
			requests := make([]*http.Request, testdb.Workers)
			for i := range requests {
				requests[i] = upload(t, sql, testPhrase)
			}
			// 先讀住一張表，第一個還原會停在等鎖，其他人一定是在它進行中送出。
			gate, err := db.Pool.Begin(t.Context())
			if err != nil {
				t.Fatal(err)
			}
			if _, err := gate.Exec(t.Context(), "SELECT * FROM fixture"); err != nil {
				t.Fatal(err)
			}
			var done atomic.Int64
			responses := make([]*httptest.ResponseRecorder, testdb.Workers)
			finished := make(chan struct{})
			go func() {
				defer close(finished)
				testdb.Together(testdb.Workers, func(i int) {
					defer done.Add(1)
					responses[i] = h.do(requests[i], "super")
				})
			}()
			waitFor(t, "每個請求都已結束或在等鎖", func() bool {
				return int(done.Load())+testdb.One[int](t, db, "SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'") >= testdb.Workers
			})
			if err := gate.Commit(t.Context()); err != nil {
				t.Fatal(err)
			}
			<-finished
			got, copies := testdb.Statuses(responses), len(h.copies())
			if locked && (got[200] != 1 || got[409] != testdb.Workers-1 || copies != 1) {
				t.Errorf("應只有一個還原：%v，回復副本 %d 份", got, copies)
			}
			if !locked && got[409] != 0 {
				t.Errorf("對照組不應有人被拒絕：%v", got)
			}
			if h.note() != "restored" {
				t.Error("還原後的資料不對")
			}
		})
	}
}

// 20 個人同時按「立即備份」，只排入一筆。對照組拿掉唯一索引。
func TestOneBackupRequest(t *testing.T) {
	for _, indexed := range []bool{false, true} {
		t.Run(fmt.Sprintf("唯一索引=%t", indexed), func(t *testing.T) {
			db := testdb.NewSize(t, testdb.Workers)
			if !indexed {
				testdb.Exec(t, db, "DROP INDEX idx_restic_backup_one_active")
			}
			r := newResticSite(t, db, nil)
			testdb.Warm(t, db, testdb.Workers)
			got := testdb.Statuses(testdb.Contend(t, db, r, func(int) *http.Request {
				req := httptest.NewRequestWithContext(t.Context(), "POST", "/api/database/restic", strings.NewReader(""))
				req.Header.Set("X-Test-User", "super")
				return req
			}))
			saved := testdb.One[int](t, db, "SELECT count(*) FROM restic_backup_runs")
			if got[202] != saved || got[202]+got[409] != testdb.Workers || indexed != (saved == 1) {
				t.Errorf("回應 %v，存了 %d 筆", got, saved)
			}
		})
	}
}
