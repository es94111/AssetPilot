package userdata_test

import (
	"archive/zip"
	"bytes"
	"errors"
	"net/http"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/testapp"
	"github.com/es94111/AssetPilot/server/internal/testdb"
	"github.com/es94111/AssetPilot/server/internal/userdata"
)

// 48 號審查：測試失敗代表問題存在。

func review48Zip(t *testing.T, files map[string][]byte) []byte {
	t.Helper()
	var b bytes.Buffer
	z := zip.NewWriter(&b)
	for name, body := range files {
		w, err := z.Create(name)
		if err != nil {
			t.Fatal(err)
		}
		if _, err := w.Write(body); err != nil {
			t.Fatal(err)
		}
	}
	if err := z.Close(); err != nil {
		t.Fatal(err)
	}
	return b.Bytes()
}

const review48Manifest = `{"format":"assetpilot-user-bundle","version":1}`

// 任何登入的使用者都能上傳資料包。解壓縮的上限是 1 GiB，但解析後的物件比文字大很多倍。
// 這裡只用 30 MB 的內容量出倍數，1 GiB 就是 34 倍。
func TestReview48BundleExhaustsMemory(t *testing.T) {
	s := testdb.New(t)
	testapp.User(t, s, "u1", "")
	a := testapp.New(t, s, testapp.Options{})
	a.Token("u1")
	const size = 30 << 20
	list := append([]byte("["), bytes.Repeat([]byte("{},"), size/3)...)
	body := review48Zip(t, map[string][]byte{"manifest.json": []byte(review48Manifest), "data/accounts.json": append(list, "{}]"...)})
	runtime.GC()
	var before, now runtime.MemStats
	runtime.ReadMemStats(&before)
	done, peak := make(chan int, 1), uint64(0)
	go func() { done <- a.Do("u1", "POST", bundlePath, body).Code }()
	for code := 0; code == 0; {
		select {
		case code = <-done:
			t.Log("回應", code)
		case <-time.After(20 * time.Millisecond):
			runtime.ReadMemStats(&now)
			peak = max(peak, now.HeapAlloc-min(before.HeapAlloc, now.HeapAlloc))
		}
	}
	if peak > 300<<20 {
		t.Errorf("上傳 %d KB，解開後 %d MB，記憶體多用了 %d MB。上限 1 GiB 的內容約需要 %d GB",
			len(body)>>10, size>>20, peak>>20, peak*(1<<30/size)>>30)
	}
}

// 被竄改的資料包不能動到別人的資料，也不能讓自己的資料指向別人的。
func TestReview48BundlePointsAtOthers(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	for _, id := range []string{"victim", "attacker"} {
		testapp.User(t, s, id, "")
	}
	testdb.Exec(t, s, "INSERT INTO accounts (id, user_id, name) VALUES ('va', 'victim', '受害者的帳戶')")
	testdb.Exec(t, s, "INSERT INTO categories (id, user_id, name, type) VALUES ('vc', 'victim', '受害者的分類', 'expense')")
	testdb.Exec(t, s, "INSERT INTO transactions (id, user_id, type, amount, date, account_id, category_id) VALUES ('vt', 'victim', 'expense', 1, '2026-12-01', 'va', 'vc')")
	a := testapp.New(t, s, testapp.Options{})
	before := strings.Join(query(t, s, "SELECT to_jsonb(x)::text FROM (SELECT * FROM transactions WHERE user_id = 'victim') x"), "")
	code, got := restore(t, a, "attacker", "", review48Zip(t, map[string][]byte{
		"manifest.json": []byte(review48Manifest),
		"data/transactions.json": []byte(`[{"id":"vt","user_id":"victim","type":"income","amount":999,"date":"2026-12-01"},
			{"id":"at","user_id":"victim","type":"expense","amount":5,"date":"2026-12-01","account_id":"va","category_id":"vc"}]`),
	}))
	if code != 200 {
		t.Fatal(code, got)
	}
	if after := strings.Join(query(t, s, "SELECT to_jsonb(x)::text FROM (SELECT * FROM transactions WHERE user_id = 'victim') x"), ""); after != before {
		t.Errorf("受害者的交易被改動：%s", after)
	}
	for _, path := range []string{"/api/transactions", "/api/reports?type=expense&from=2026-12-01&to=2026-12-31", "/api/dashboard"} {
		if w := a.Do("attacker", "GET", path, nil); strings.Contains(w.Body.String(), "受害者") {
			t.Errorf("%s 看得到別人的名稱：%.400s", path, w.Body)
		}
	}
}

type offlineS3 struct{}

func (offlineS3) SimulatesNetwork() {}

func (offlineS3) RoundTrip(*http.Request) (*http.Response, error) {
	return nil, errors.New("儲存服務暫時連不上")
}

// 刪除帳號時儲存服務剛好連不上：帳號刪掉了，照片永遠留在 S3，只剩一行紀錄，沒有地方記得要再刪。
func TestReview48DeletedPhotosStayInS3(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	testapp.User(t, s, "u1", "")
	testdb.Exec(t, s, `INSERT INTO transaction_attachments (id, user_id, transaction_id, storage, object_key, filename, mime_type, byte_size, created_at)
		VALUES ('p', 'u1', 'tx', 's3', 'assetpilot/transaction-photos/u1/tx/p.jpg', 'a', 'image/jpeg', 1, 1)`)
	a := testapp.New(t, s, testapp.Options{HTTP: offlineS3{}, Env: map[string]string{
		"MEGA_S4_ACCESS_KEY_ID": "id", "MEGA_S4_SECRET_ACCESS_KEY": "secret", "MEGA_S4_BUCKET": "photos",
		"TRANSACTION_PHOTO_LOCAL_DIR": filepath.Join(t.TempDir(), "photos"),
	}})
	if _, err := userdata.DeleteUser(t.Context(), a.Deps, "u1", func(pgx.Tx, dbq.AdminUserRow) error { return nil }); err != nil {
		t.Fatal(err)
	}
	found := false
	for _, row := range dump(t, s) {
		found = found || strings.Contains(row, "assetpilot/transaction-photos/u1/tx/p.jpg")
	}
	if !found {
		t.Error("S3 上的照片還在，資料庫已經沒有任何紀錄可以找到它")
	}
}

// review48Heavy 改成 true 才執行下面的對照組。它會用掉約 4.5 GB 記憶體和一分鐘，這台電腦有多人共用。
const review48Heavy = false

// 對照組：Node 對同樣的資料包。內容 200 MB，上傳大小約 200 KB。
// 2026-12-23 執行一次的結果：FATAL ERROR: Reached heap limit Allocation failed - JavaScript heap out of memory。
func TestReview48NodeBundleExhaustsMemory(t *testing.T) {
	if !review48Heavy {
		t.Skip("占用大量記憶體，需要時再打開")
	}
	s := testdb.New(t)
	testapp.User(t, s, "u1", "")
	const size = 200 << 20
	list := append([]byte("["), bytes.Repeat([]byte("{},"), size/3)...)
	body := review48Zip(t, map[string][]byte{"manifest.json": []byte(review48Manifest), "data/accounts.json": append(list, "{}]"...)})
	file := filepath.Join(t.TempDir(), "bomb.zip")
	if err := os.WriteFile(file, body, 0o600); err != nil {
		t.Fatal(err)
	}
	t.Logf("上傳 %d KB", len(body)>>10)
	out := node(t, s, t.TempDir(), step{Action: "restore", UserID: "u1", File: file}) // 程式中止時會在這裡失敗
	t.Log("Node 沒有中止：", out[0].Error)
}
