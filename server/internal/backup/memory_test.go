package backup

import (
	"context"
	"os"
	"runtime"
	"strconv"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// peak 執行 fn，回傳期間堆積記憶體最多增加了多少。
func peak(fn func()) uint64 {
	var m runtime.MemStats
	runtime.GC()
	runtime.ReadMemStats(&m)
	start, highest := m.HeapAlloc, m.HeapAlloc
	stop, done := make(chan struct{}), make(chan struct{})
	go func() {
		defer close(done)
		for {
			select {
			case <-stop:
				return
			case <-time.After(5 * time.Millisecond):
				runtime.ReadMemStats(&m)
				highest = max(highest, m.HeapAlloc)
			}
		}
	}()
	fn()
	close(stop)
	<-done
	return highest - start
}

// 匯出、還原（含回復副本）用到的記憶體和資料庫大小無關。密語的計算固定要 32 MiB。
//
// 平常用 48 MiB 的資料，要量更大的資料庫時設定 BACKUP_TEST_MIB。不能和其他測試同時執行。
// 實測 29 MiB 的備份分別增加 33 與 55 MiB，172 MiB 的備份是 36 與 63 MiB。
func TestMemoryStaysFlat(t *testing.T) {
	size := 48
	if n, err := strconv.Atoi(config.FromOS().Get("BACKUP_TEST_MIB")); err == nil {
		size = n
	}
	s := testdb.New(t)
	service := newService(t, s, nil)
	testdb.Exec(t, s, "CREATE TABLE bulk (id bigint PRIMARY KEY, note text)")
	testdb.Exec(t, s, "INSERT INTO bulk SELECT i, repeat('測試資料 ''x'' ', 45) FROM generate_series(1, $1) i", size*1024*1024/1000)
	const limit = 72 << 20 // 整份備份放進記憶體至少會增加 80 MiB
	var file string
	exported := peak(func() {
		f, written, err := service.encryptedFile(t.Context(), testPhrase)
		if err != nil {
			t.Fatal(err)
		}
		if written < int64(size)<<20*9/10 {
			t.Fatalf("備份只有 %d 位元組，量不出差異", written)
		}
		t.Logf("備份檔 %d MiB", written>>20)
		out := tempFile(t)
		if _, err := out.ReadFrom(f); err != nil {
			t.Fatal(err)
		}
		_ = f.Close()
		file = out.Name()
	})
	before := testdb.One[string](t, s, "SELECT count(*) || md5(string_agg(md5(bulk::text), '' ORDER BY id)) FROM bulk")
	begin := time.Now()
	restored := peak(func() {
		key, err := newArchiveKey(testPhrase)
		if err != nil {
			t.Fatal(err)
		}
		err = service.RestoreSQL(t.Context(), openFile(t, file), RestoreOptions{BeforeApply: func(ctx context.Context, tx pgx.Tx, _ []string) error {
			_, _, err := writeSnapshot(ctx, tx, service.d.Env, key, fixedNow)
			return err
		}})
		if err != nil {
			t.Fatal(err)
		}
	})
	spent := time.Since(begin).Round(10 * time.Millisecond)
	if after := testdb.One[string](t, s, "SELECT count(*) || md5(string_agg(md5(bulk::text), '' ORDER BY id)) FROM bulk"); after != before {
		t.Error("還原後的內容不同")
	}
	t.Logf("匯出最多增加 %d MiB，還原最多增加 %d MiB，還原（含寫回復副本）花了 %v", exported>>20, restored>>20, spent)
	if exported > limit || restored > limit {
		t.Errorf("超過 %d MiB，可能把整份資料放進了記憶體", limit>>20)
	}
	_ = os.Remove(file)
}
