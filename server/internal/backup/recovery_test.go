package backup

import (
	"context"
	"fmt"
	"net"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func want422(t testing.TB, _ *site, w *httptest.ResponseRecorder) reply {
	t.Helper()
	return want(t, "不支援的資料表", w, 422, "unsupported_tables")
}

// throughCutter 的資料庫連線會經過 commitCutter，還原鎖則直接連線。
func throughCutter(t testing.TB, real *store.Store) (*site, *commitCutter) {
	t.Helper()
	c := real.Pool.Config().ConnConfig
	cut := cutAfterCommit(t, net.JoinHostPort(c.Host, fmt.Sprint(c.Port)))
	through, err := store.OpenTimeout(t.Context(), fmt.Sprintf("postgres://%s:%s@%s/%s", c.User, c.Password, cut.addr, c.Database), 5, 10*time.Second)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(through.Pool.Close)
	return newSite(t, through, map[string]string{"DATABASE_URL": databaseURL(real)}), cut
}

// 還原的結果不明時，會用回復副本再還原一次。從頭到尾只能暫停一次：中間若恢復服務，
// 這時存進來的資料會被第二次還原蓋掉，也不在任何副本裡。
func TestServiceStaysPausedUntilRecovered(t *testing.T) {
	t.Parallel()
	real := testdb.New(t)
	testdb.User(t, real, "u1")
	h, cut := throughCutter(t, real)
	h.s.confirmWait = 0 // 資料庫一直連不上，問不到結果
	sql := dumpText(t, h.s, SQLOptions{})
	var events []string
	h.s.d.Pause = func() func(context.Context) {
		events = append(events, "暫停")
		return func(context.Context) {
			events = append(events, "恢復")
			testdb.Exec(t, real, "INSERT INTO accounts (id, user_id, name) VALUES ('after', 'u1', '恢復服務後新增的帳戶')")
		}
	}
	cut.armed.Store(true)
	want(t, "COMMIT 的回覆遺失", h.do(upload(t, []byte(sql), testPhrase), "super"), 422, "RESTORE_FAILED_ROLLED_BACK")
	if !cut.committed.Load() || strings.Join(events, "") != "暫停恢復" {
		t.Errorf("COMMIT 已完成=%t，順序是 %v", cut.committed.Load(), events)
	}
	if testdb.One[int](t, real, "SELECT count(*) FROM accounts WHERE id = 'after'") != 1 {
		t.Error("恢復服務後存檔成功的帳戶不見了")
	}
}

// COMMIT 已經完成、只是回覆遺失時，問資料庫就知道結果，不必用回復副本再還原一次。
func TestLostCommitIsConfirmed(t *testing.T) {
	t.Parallel()
	real := testdb.New(t)
	prepareNote(t, real)
	h, cut := throughCutter(t, real)
	sql := dumpText(t, h.s, SQLOptions{})
	saved := testdb.One[string](t, real, "SELECT note FROM fixture")
	testdb.Exec(t, real, "UPDATE fixture SET note = '還原前'")
	pauses := 0
	h.s.d.Pause = func() func(context.Context) { pauses++; return func(context.Context) {} }
	cut.armed.Store(true)
	want(t, "COMMIT 的回覆遺失", h.do(upload(t, []byte(sql), testPhrase), "super"), 200, "")
	if got := testdb.One[string](t, real, "SELECT note FROM fixture"); !cut.committed.Load() || got != saved || pauses != 1 {
		t.Errorf("COMMIT 已完成=%t，內容 %q，應為 %q，暫停 %d 次", cut.committed.Load(), got, saved, pauses)
	}
	if n := testdb.One[int](t, real, "SELECT count(*) FROM data_operation_audit_log WHERE action = 'restore_failed'"); n != 0 {
		t.Error("還原成功卻記成失敗")
	}
}

// 寫回復副本時程式被強制結束（停電、記憶體不足），留下的檔案要在下一次還原時清掉。
func TestUnfinishedSnapshotIsRemoved(t *testing.T) {
	t.Parallel()
	h := newSite(t, testdb.New(t), nil)
	prepareNote(t, h.s.d.Store)
	if err := os.MkdirAll(h.folder(), 0o700); err != nil {
		t.Fatal(err)
	}
	for _, name := range []string{archiveName("before-restore", fixedNow) + ".tmp", "my-notes.tmp"} {
		if err := os.WriteFile(filepath.Join(h.folder(), name), []byte("寫到一半"), 0o600); err != nil {
			t.Fatal(err)
		}
	}
	got := want(t, "還原", h.do(upload(t, []byte(dumpText(t, h.s, SQLOptions{})), testPhrase), "super"), 200, "")
	var left []string
	for _, f := range h.copies() {
		left = append(left, f.Name())
	}
	if len(left) != 2 || left[0] != filepath.Base(got.Before) || left[1] != "my-notes.tmp" {
		t.Errorf("資料夾裡有 %q", left)
	}
}

// 持有還原鎖的連線斷掉之後，別人就能拿到鎖，所以進行中的工作要立刻停止。
func TestLostLockStopsTheWork(t *testing.T) {
	t.Parallel()
	s := newService(t, testdb.New(t), nil)
	err := s.WithRestoreLock(t.Context(), func(ctx context.Context) error {
		dropLock(t, s.d.Store)
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-time.After(20 * time.Second):
			return nil
		}
	})
	if err == nil || !strings.Contains(err.Error(), errLockLost.Error()) {
		t.Errorf("得到 %v", err)
	}
	if err := s.WithRestoreLock(t.Context(), func(ctx context.Context) error { return ctx.Err() }); err != nil {
		t.Error("之後應能重新取得：", err)
	}
}

// 還原途中失去鎖：這次還原要取消，資料不變，而且回報已回復。
func TestLostLockCancelsRestore(t *testing.T) {
	t.Parallel()
	h := newSite(t, testdb.New(t), nil)
	db := h.s.d.Store
	prepareNote(t, db)
	sql := dumpText(t, h.s, SQLOptions{})
	testdb.Exec(t, db, "UPDATE fixture SET note = 'current'")
	h.s.d.Pause = func() func(context.Context) {
		dropLock(t, db)
		return func(context.Context) {}
	}
	// 先讀住一張表，還原會停在等鎖，直到發現鎖已經失去。
	gate, err := db.Pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = gate.Rollback(context.WithoutCancel(t.Context())) }()
	if _, err := gate.Exec(t.Context(), "SELECT * FROM fixture"); err != nil {
		t.Fatal(err)
	}
	if w := h.do(upload(t, []byte(sql), testPhrase), "super"); w.Code == 200 {
		t.Error("失去鎖之後仍然還原：", w.Body)
	}
	if h.note() != "current" {
		t.Error("資料改變了")
	}
}

// dropLock 中斷持有諮詢鎖的連線。
func dropLock(t testing.TB, s *store.Store) {
	t.Helper()
	if n := testdb.One[int](t, s, `SELECT count(pg_terminate_backend(pid)) FROM (SELECT DISTINCT pid FROM pg_locks
		WHERE locktype = 'advisory' AND database = (SELECT oid FROM pg_database WHERE datname = current_database())) x`); n != 1 {
		t.Errorf("中斷了 %d 條連線", n)
	}
}

// 有別的查詢一直沒結束時，原因是等不到資料表，不能叫管理員去檢查磁碟。
func TestBusyDatabaseIsExplained(t *testing.T) {
	t.Parallel()
	h := newSite(t, testdb.New(t), nil)
	h.s.lockWait = 200 * time.Millisecond
	sql := dumpText(t, h.s, SQLOptions{})
	tx, err := h.s.d.Store.Pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = tx.Rollback(context.WithoutCancel(t.Context())) }()
	if _, err := tx.Exec(t.Context(), "SELECT count(*) FROM users"); err != nil {
		t.Fatal(err)
	}
	want(t, "等不到鎖", h.do(upload(t, []byte(sql), testPhrase), "super"), 503, "database_busy")
	if len(h.copies()) > 0 {
		t.Error("還沒開始就留下副本")
	}
	if got := testdb.One[string](t, h.s.d.Store, "SELECT metadata FROM data_operation_audit_log WHERE action = 'restore_failed'"); !strings.Contains(got, "database_busy") {
		t.Error("稽核內容：", got)
	}
}
