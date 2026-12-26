package backup

import (
	"context"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// slowBackup 只有幾百個字，但正規表示式每一列都要算很久。這種寫法仍在允許清單內，靠總期限處理。
func slowBackup() string {
	return backupOf(carrier, strings.Repeat(`INSERT INTO "carrier" ("note") VALUES ('`+strings.Repeat("a", 300)+`');`+"\n", 5),
		`ALTER TABLE "carrier" ADD CONSTRAINT "c" CHECK (note ~ '^(a*)(a*)(a*)(a*)\4\3\2\1ab*$'::text);`)
}

// 算太久的備份要自己停下來，資料不變，並說明原因。期間網站是 503，不能一直等下去。
func TestSlowBackupIsStopped(t *testing.T) {
	t.Parallel()
	db := testdb.New(t)
	h := newSite(t, db, nil)
	prepareNote(t, db)
	h.s.restoreLimit = 3 * time.Second
	resumed := false
	h.s.d.Pause = func() func(context.Context) { return func(context.Context) { resumed = true } }
	begin := time.Now()
	w := h.do(upload(t, []byte(slowBackup()), testPhrase), "super")
	want(t, "算太久", w, 422, "RESTORE_FAILED_ROLLED_BACK")
	if spent := time.Since(begin); spent > 30*time.Second || !strings.Contains(w.Body.String(), "在 3 秒內沒有還原完成") {
		t.Errorf("花了 %v：%s", spent, w.Body)
	}
	if h.note() != "original" || !resumed || testdb.One[bool](t, db, "SELECT to_regclass('carrier') IS NOT NULL") {
		t.Error("取消後資料改變，或沒有恢復服務")
	}
	// 還在存回復副本時期限就到了，也不能說成磁碟的問題。
	h.s.restoreLimit = time.Millisecond
	w = h.do(upload(t, []byte(slowBackup()), testPhrase), "super")
	want(t, "一開始就逾時", w, 422, "RESTORE_FAILED_ROLLED_BACK")
}

const childDatabase, childFile = "RESTORE_CHILD_DATABASE", "RESTORE_CHILD_FILE"

// killRestoring 在另一個程序還原 file，等到資料庫開始執行 statement 開頭的那一句就強制結束它。
func killRestoring(t *testing.T, db *store.Store, file, statement string) {
	t.Helper()
	child := exec.CommandContext(t.Context(), os.Args[0], "-test.run=^TestKilledDuringRestore$")
	child.Env = append(os.Environ(), childDatabase+"="+databaseURL(db), childFile+"="+file)
	if err := child.Start(); err != nil {
		t.Fatal(err)
	}
	waitFor(t, "開始執行 "+statement, func() bool { return running(t, db, statement) })
	_ = child.Process.Kill()
	_ = child.Wait()
}

func running(t *testing.T, db *store.Store, statement string) bool {
	t.Helper()
	return testdb.One[bool](t, db, "SELECT EXISTS (SELECT 1 FROM pg_stat_activity WHERE datname = current_database() AND pid <> pg_backend_pid() AND state = 'active' AND starts_with(query, $1))", statement)
}

// 還原到一半時程式被強制結束，資料庫要完全不變，鎖也要放開，接著可以重新還原。
func TestKilledDuringRestore(t *testing.T) {
	if url := os.Getenv(childDatabase); url != "" {
		s, err := store.OpenTimeout(t.Context(), url, 5, 30*time.Second)
		if err != nil {
			t.Fatal(err)
		}
		t.Log(newService(t, s, nil).RestoreSQL(t.Context(), SQLFile(os.Getenv(childFile)), RestoreOptions{}))
		return
	}
	t.Parallel()
	db := testdb.New(t)
	fill(t, db, goBigint)
	s, file := newService(t, db, nil), filepath.Join(t.TempDir(), "backup.sql")
	own := dumpText(t, s, SQLOptions{})
	var extra strings.Builder
	for i := range 200_000 {
		fmt.Fprintf(&extra, `INSERT INTO "deleted_defaults" ("user_id", "default_key", "deleted_at") VALUES ('killed', '%d', 0);`+"\n", i)
	}
	if err := os.WriteFile(file, []byte(strings.Replace(own, "-- constraints", extra.String()+"-- constraints", 1)), 0o600); err != nil {
		t.Fatal(err)
	}
	before, shape := contents(t, db), structure(t, db)
	killRestoring(t, db, file, `INSERT INTO public."deleted_defaults"`)
	diff(t, "被強制結束後", contents(t, db), before)
	if structure(t, db) != shape {
		t.Error("結構改變")
	}
	if err := s.RestoreSQL(t.Context(), SQLText(own), RestoreOptions{}); err != nil {
		t.Errorf("之後無法重新還原：%v", err)
	}
	diff(t, "重新還原後", contents(t, db), forgotten(before))
}

// 管理員重新啟動網站時，資料庫也要放棄還沒算完的那一句，否則所有資料表仍然鎖著，新的程式讀不到資料。
func TestRestartStopsSlowBackup(t *testing.T) {
	t.Parallel()
	db, file := testdb.New(t), filepath.Join(t.TempDir(), "backup.sql")
	if err := os.WriteFile(file, []byte(slowBackup()), 0o600); err != nil {
		t.Fatal(err)
	}
	const slow = `ALTER TABLE public."carrier"`
	killRestoring(t, db, file, slow)
	waitFor(t, "資料庫停止計算", func() bool { return !running(t, db, slow) })
	testdb.One[int](t, db, "SELECT count(*) FROM users")
}
