package backup

import (
	"context"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/attachments"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 48 號審查：測試失敗代表問題存在。

// 備份途中有人刪除一張照片，整次備份就失敗，而且要等到下一個時段（預設 6 小時）才會再試。
func TestReview48DeletingPhotoFailsBackup(t *testing.T) {
	t.Parallel()
	r := newResticSite(t, testdb.New(t), nil)
	r.seed()
	r.attach("photo", "local")
	testdb.Exec(t, r.s.d.Store, "UPDATE restic_backup_settings SET enabled = TRUE, interval_hours = 6, schedule_started_at = 0")
	// 匯出資料庫時使用者刪除照片。captureDeployment 在匯出之後、讀照片之前執行，用它的檔案當成觸發點。
	stop := func(ctx context.Context) error {
		found, err := attachments.From(r.s.d).Delete(ctx, "owner", "tx", "photo")
		if err == nil && !found {
			t.Error("沒有刪到照片")
		}
		return err
	}
	conn, err := r.s.maintenanceConn(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = conn.Close(t.Context()) }()
	dir := t.TempDir()
	calls := 0
	watch := func() func() {
		if calls++; calls == 2 { // 第 1 次在匯出資料庫時，第 2 次是匯出完成
			if err := stop(t.Context()); err != nil {
				t.Error(err)
			}
		}
		return func() {}
	}
	if _, err := r.s.capture(t.Context(), conn, watch, dir, "11111111-2222-3333-4444-555555555555"); err != nil {
		t.Errorf("使用者正常刪除一張照片，整次備份失敗：%v", err)
	}
}

// 持有還原鎖的連線斷掉之後，正在執行的工作不知道，另一個還原或備份可以同時開始。
func TestReview48LostLockIsNotNoticed(t *testing.T) {
	t.Parallel()
	s := newService(t, testdb.New(t), nil)
	overlapped, cancelled := false, false
	err := s.WithRestoreLock(t.Context(), func(ctx context.Context) error {
		if n := testdb.One[int](t, s.d.Store, `SELECT count(pg_terminate_backend(pid)) FROM (SELECT DISTINCT pid FROM pg_locks
			WHERE locktype = 'advisory' AND database = (SELECT oid FROM pg_database WHERE datname = current_database())) x`); n != 1 {
			t.Fatalf("中斷了 %d 條連線", n)
		}
		waitFor(t, "鎖放開", func() bool {
			err := s.WithRestoreLock(t.Context(), func(context.Context) error { overlapped = true; return nil })
			return err == nil
		})
		cancelled = ctx.Err() != nil
		return nil
	})
	if overlapped && !cancelled {
		t.Errorf("兩個工作同時持有還原鎖，前一個沒有被取消（最後的錯誤：%v）", err)
	}
}

// 有一個很久的查詢還沒結束時，等 30 秒後放棄，告訴管理員的原因卻是磁碟。
func TestReview48LockTimeoutBlamesDisk(t *testing.T) {
	t.Parallel()
	h := newSite(t, testdb.New(t), nil)
	tx, err := h.s.d.Store.Pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = tx.Rollback(t.Context()) }()
	if _, err := tx.Exec(t.Context(), "SELECT count(*) FROM users"); err != nil {
		t.Fatal(err)
	}
	w := h.do(upload(t, []byte(dumpText(t, h.s, SQLOptions{})), testPhrase), "super")
	if want := "無法建立還原前的加密副本，請檢查 backups/ 目錄與可用空間。"; w.Code == 500 && strings.Contains(w.Body.String(), want) {
		t.Errorf("原因是等不到資料表的鎖，回應卻是 %s", w.Body)
	}
	if _, err := os.Stat(filepath.Join(h.folder())); err == nil {
		t.Log("backups 目錄根本還沒用到")
	}
}
