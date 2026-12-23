package userdata_test

import (
	"archive/zip"
	"bytes"
	"encoding/binary"
	"flag"
	"fmt"
	"io"
	"net/http/httptest"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapp"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// peak 量測 work 執行期間記憶體最多增加多少 MiB。使用它的測試不能同時執行。
func peak(work func()) uint64 {
	runtime.GC()
	var start runtime.MemStats
	runtime.ReadMemStats(&start)
	var most atomic.Uint64
	stop, stopped := make(chan struct{}), make(chan struct{})
	go func() {
		defer close(stopped)
		for {
			var m runtime.MemStats
			runtime.ReadMemStats(&m)
			most.Store(max(most.Load(), m.HeapAlloc))
			select {
			case <-stop:
				return
			case <-time.After(2 * time.Millisecond):
			}
		}
	}()
	work()
	close(stop)
	<-stopped
	return (max(most.Load(), start.HeapAlloc) - start.HeapAlloc) >> 20
}

// repeated 產生內容重複的 ZIP，邊產生邊壓縮，測試本身不占用解開後的大小。
func repeated(t *testing.T, name, head, item, tail string, times int) []byte {
	t.Helper()
	var out bytes.Buffer
	w := zip.NewWriter(&out)
	add := func(name string, parts func(io.Writer)) {
		f, err := w.Create(name)
		if err != nil {
			t.Fatal(err)
		}
		parts(f)
	}
	add("manifest.json", func(f io.Writer) { _, _ = io.WriteString(f, manifest) })
	add(name, func(f io.Writer) {
		_, _ = io.WriteString(f, head)
		chunk := strings.Repeat(item, 1000)
		for range times / 1000 {
			_, _ = io.WriteString(f, chunk)
		}
		_, _ = io.WriteString(f, tail)
	})
	if err := w.Close(); err != nil {
		t.Fatal(err)
	}
	return out.Bytes()
}

// 很小的上傳可以解壓縮成很大的內容。每一種都要在用掉大量記憶體之前拒絕，並說明原因。
func TestBundleLimits(t *testing.T) {
	s := testdb.New(t)
	testapp.User(t, s, "u", "")
	a := testapp.New(t, s, testapp.Options{})
	a.Token("u")

	// 目錄裡有 10 萬個檔案，標頭寫的數量是假的。
	var many bytes.Buffer
	for range 100_000 {
		many.Write([]byte("PK\x01\x02"))
		many.Write(make([]byte, 42))
	}
	end := make([]byte, 22)
	copy(end, "PK\x05\x06")
	binary.LittleEndian.PutUint16(end[10:], uint16(100_000%65536))
	binary.LittleEndian.PutUint32(end[12:], uint32(many.Len()))
	many.Write(end)

	for _, c := range []struct {
		name, want string
		body       []byte
	}{
		{"空白列", "", repeated(t, "data/accounts.json", "[", "{},", "{}]", 10_000_000)},
		{"不是物件的項目", "data/accounts.json 超過 200000 列，無法還原", repeated(t, "data/accounts.json", "[", "0,", "0]", 30_000_000)},
		{"一列很長", "data/accounts.json 有一列超過 1 MB，無法還原", repeated(t, "data/accounts.json", `[{"id":"`, "xxxxxxxxxx", `"}]`, 10_000_000)},
		{"一列有很多欄位", "data/accounts.json 有一列超過 1 MB，無法還原", repeated(t, "data/accounts.json", `[{`, `"a":0,`, `"id":1}]`, 10_000_000)},
		{"巢狀太深", "data/accounts.json 的巢狀超過 16 層，無法還原", makeZip(t, entry{"manifest.json", manifest}, entry{"data/accounts.json", `[{"id":` + strings.Repeat("[", 17) + strings.Repeat("]", 17) + `}]`})},
		{"巢狀極深", "data/accounts.json 格式錯誤，備份檔可能已損毀", repeated(t, "data/accounts.json", `[{"id":`, "[", "", 1_000_000)},
		{"整份是一個大物件", "data/accounts.json 有一列超過 1 MB，無法還原", repeated(t, "data/accounts.json", `{`, `"a":[],`, `"b":0}`, 10_000_000)},
		{"資料解開後太大", "備份檔裡的資料解開後太大，無法還原", repeated(t, "data/other.json", "", strings.Repeat(" ", 1100), "", 1_000_000)},
		{"單張照片太大", "備份檔裡的照片有一個超過 50 MB，無法還原", repeated(t, "attachments/x", "", strings.Repeat("x", 60), "", 1_000_000)},
		{"檔案太多", "備份檔裡的檔案超過 20000 個，無法還原", many.Bytes()},
	} {
		t.Run(c.name, func(t *testing.T) {
			code, message := 0, ""
			used := peak(func() {
				w := a.Do("u", "POST", bundlePath, c.body)
				code, message = w.Code, w.Body.String()
			})
			t.Logf("上傳 %d KB，記憶體最多增加 %d MiB，回應 %d %s", len(c.body)>>10, used, code, message)
			if c.want != "" && (code != 400 || message != reject(c.want)) || c.want == "" && code < 400 {
				t.Errorf("得到 %d %s", code, message)
			}
			if used > 64 {
				t.Errorf("記憶體增加 %d MiB", used)
			}
		})
	}
	if n := testdb.One[int](t, s, "SELECT count(*) FROM accounts"); n != 0 {
		t.Errorf("被拒絕的備份寫入了 %d 列", n)
	}
}

// quietly 準備或清除資料時關閉觸發器，不然光是配對發票就要一分鐘。還原時照常觸發。
func quietly(t *testing.T, s *store.Store, sql string) {
	t.Helper()
	if err := s.InTx(t.Context(), func(tx pgx.Tx) error {
		if _, err := tx.Exec(t.Context(), "SET LOCAL session_replication_role = replica"); err != nil {
			return err
		}
		_, err := tx.Exec(t.Context(), sql)
		return err
	}); err != nil {
		t.Fatal(err)
	}
}

// 平常只用 2 萬筆，要量 20 萬筆時加上 -rows 200000。資料庫的發票配對觸發器每筆約 0.3 毫秒，所以會跑一分鐘以上。
var largeRows = flag.Int("rows", 20_000, "TestLargeAccount 的交易筆數")

// 大量交易與 6 張照片的正常帳號：匯出、還原到空的帳號、再匯出，內容相同，
// 而且記憶體用量和筆數無關。時間與最高用量寫在紀錄裡。
func TestLargeAccount(t *testing.T) {
	rows := *largeRows
	s, photos := testdb.New(t), t.TempDir()
	testapp.User(t, s, "big", "")
	testdb.Exec(t, s, "INSERT INTO accounts (id, user_id, name) VALUES ('a', 'big', '現金')")
	testdb.Exec(t, s, "INSERT INTO categories (id, user_id, name, type) VALUES ('c', 'big', '餐飲', 'expense')")
	quietly(t, s, `INSERT INTO transactions (id, user_id, type, amount, original_amount, twd_amount, date, category_id, account_id, note, linked_id, created_at, updated_at)
		SELECT md5(i::text), 'big', 'expense', i, i, i, to_char(DATE '2000-01-01' + i / 30, 'YYYY-MM-DD'), 'c', 'a', '早餐和咖啡 ' || i, CASE WHEN i % 10 = 0 THEN md5((i % `+fmt.Sprint(rows)+` + 1)::text) ELSE '' END, i, i
		FROM generate_series(1, `+fmt.Sprint(rows)+`) i`)
	large := append([]byte("\x89PNG\r\n\x1a\n"), bytes.Repeat([]byte("0123456789"), 900_000)...)
	for i := range 6 {
		name := fmt.Sprintf("%032d", i)
		if err := os.WriteFile(filepath.Join(photos, name), large, 0o600); err != nil {
			t.Fatal(err)
		}
		testdb.Exec(t, s, `INSERT INTO transaction_attachments (id, user_id, transaction_id, storage, local_path, filename, mime_type, byte_size, created_at)
			VALUES ($1, 'big', md5('1'), 'local', $1, 'a.png', 'image/png', $2, 1)`, name, len(large))
	}
	a := testapp.New(t, s, testapp.Options{Env: map[string]string{"TRANSACTION_PHOTO_LOCAL_DIR": photos}})
	a.Token("big")
	file := httptest.NewRecorder()
	started := time.Now()
	used := peak(func() { a.Handler.ServeHTTP(file, a.Request("big", "GET", bundlePath, nil)) })
	t.Logf("匯出 %d 筆交易：%d MB，%.1f 秒，記憶體最多增加 %d MiB", rows, file.Body.Len()>>20, time.Since(started).Seconds(), used-min(used, uint64(file.Body.Cap()>>20)))

	dump := func() string {
		return testdb.One[string](t, s, `SELECT md5(string_agg((to_jsonb(t) - 'user_id')::text, '' ORDER BY id)) || (SELECT count(*) FROM transaction_attachments) FROM transactions t`)
	}
	before := dump()
	quietly(t, s, "TRUNCATE transaction_attachments, transactions, accounts, categories CASCADE")
	testdb.Exec(t, s, "VACUUM ANALYZE transactions")
	body := file.Body.Bytes()
	limited := testapp.New(t, s, testapp.Options{Env: map[string]string{"TRANSACTION_PHOTO_LOCAL_DIR": t.TempDir()}})
	limited.Token("big")
	started = time.Now()
	code, answer := 0, ""
	used = peak(func() {
		w := limited.Do("big", "POST", bundlePath, body)
		code, answer = w.Code, w.Body.String()
	})
	t.Logf("還原：%.1f 秒，記憶體最多增加 %d MiB，%d %.60s", time.Since(started).Seconds(), used, code, answer)
	if code != 200 || dump() != before {
		t.Fatalf("還原後內容不同：%d %.300s", code, answer)
	}
	if used > 160 { // 平常約 75 到 90。電腦忙碌時垃圾回收較慢，會再高一些；整份放進記憶體則要一千多
		t.Errorf("還原時記憶體增加 %d MiB", used)
	}
}

// 暫存檔在成功、失敗時都不能留下。
func TestNoTempFilesLeft(t *testing.T) {
	folder := t.TempDir()
	t.Setenv("TMPDIR", folder)
	s := testdb.New(t)
	testapp.User(t, s, "u", "")
	a := testapp.New(t, s, testapp.Options{})
	good := a.Do("u", "GET", bundlePath, nil).Body.Bytes()
	for _, body := range [][]byte{good, []byte("x"), nil} {
		a.Do("u", "POST", bundlePath, body)
	}
	if left, err := filepath.Glob(filepath.Join(folder, "assetpilot-bundle-*")); err != nil || len(left) > 0 {
		t.Errorf("留下 %v（%v）", left, err)
	}
}
