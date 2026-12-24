package userdata_test

import (
	"fmt"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/testapp"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// photoList 是備份檔的照片清單，同一張列 times 次。
func photoList(times int) entry {
	one := `{"id":"` + photoID + `","transaction_id":"` + photoTx + `"}`
	return entry{"data/transaction_attachments.json", "[" + strings.Repeat(one+",", times-1) + one + "]"}
}

var photoOwner = entry{"data/transactions.json", `[{"id":"` + photoTx + `","type":"expense","amount":1,"date":"2026-01-01"}]`}

// 照片總量的上限只算 ZIP 裡的檔案。同一張照片列很多次而又存不進去時，不能每一列都重新解壓縮，
// 否則幾十 KB 的備份就能占住全站唯一的還原順位好幾個小時。
func TestRepeatedPhotoIsReadOnce(t *testing.T) {
	s := testdb.New(t)
	testapp.User(t, s, "u", "")
	a := testapp.New(t, s, testapp.Options{Env: map[string]string{"TRANSACTION_PHOTO_LOCAL_DIR": t.TempDir()}})
	// 比單張上限（10 MB）大的假 JPEG，所以每次都會失敗。
	body := makeZip(t, entry{"manifest.json", manifest}, photoOwner, photoList(50_000),
		entry{"attachments/" + photoID, "\xff\xd8\xff" + strings.Repeat("\x00", 49<<20)})
	start := time.Now()
	code, got := restore(t, a, "u", "", body)
	t.Logf("用了 %v", time.Since(start))
	if skipped := got.PerTable["transaction_attachments"]["skipped"]; code != 200 || got.Failed != 1 || skipped != 49_999 {
		t.Errorf("得到 %d，失敗 %d 張，略過 %d 張", code, got.Failed, skipped)
	}
}

// 儲存空間很慢時，照片超過總期限就不再嘗試，資料仍然還原。再還原一次會補上剩下的。
func TestPhotosStopAtDeadline(t *testing.T) {
	s := testdb.New(t)
	testapp.User(t, s, "u", "")
	a := testapp.New(t, s, testapp.Options{Env: map[string]string{"TRANSACTION_PHOTO_LOCAL_DIR": t.TempDir()}})
	files := []entry{{"manifest.json", manifest}, photoOwner}
	var list []string
	for i := range 3 {
		id := fmt.Sprintf("%032x", i+1)
		list = append(list, `{"id":"`+id+`","transaction_id":"`+photoTx+`"}`)
		files = append(files, entry{"attachments/" + id, string(photo)})
	}
	body := makeZip(t, append(files, entry{"data/transaction_attachments.json", "[" + strings.Join(list, ",") + "]"})...)
	clock, calls := a.Deps.Now, 0
	a.Token("u")
	a.Deps.Now = func() time.Time { // 每看一次時鐘就過 11 分鐘
		calls++
		return clock().Add(time.Duration(calls) * 11 * time.Minute)
	}
	code, got := restore(t, a, "u", "", body)
	a.Deps.Now = clock
	if code != 200 || got.Restored == 0 || got.Failed == 0 || got.Restored+got.Failed != 3 || testdb.One[int](t, s, "SELECT count(*) FROM transactions") != 1 {
		t.Fatalf("得到 %d，還原 %d 張、失敗 %d 張", code, got.Restored, got.Failed)
	}
	if code, again := restore(t, a, "u", "", body); code != 200 || again.Restored != got.Failed || again.Failed != 0 {
		t.Errorf("再還原一次得到 %d，補上 %d 張，應為 %d 張", code, again.Restored, got.Failed)
	}
}

// NUMERIC 與 BIGINT 超過 JavaScript 數字的精確度時，還原後仍要和原本相同。放得下的維持數字，格式不變。
func TestBundleKeepsNumbers(t *testing.T) {
	s := testdb.New(t)
	testapp.User(t, s, "u", "")
	a := testapp.New(t, s, testapp.Options{})
	values := []string{"0", "-1.5", "999999999999999", "9007199254740993", "1234567890123.45678901", "0.1", "0.12345678901234567890123", "1000000000000000000000", "-99999999999999999999.99", "1e-30", "1e400"}
	for i, v := range values {
		testdb.Exec(t, s, "INSERT INTO accounts (id, user_id, name, initial_balance) VALUES ($1, 'u', $1, $2::text::numeric)", fmt.Sprintf("a%02d", i), v)
	}
	const read = "SELECT string_agg(trim_scale(initial_balance)::text, ' ' ORDER BY id) FROM accounts"
	before := testdb.One[string](t, s, read)
	file := a.Do("u", "GET", bundlePath, nil).Body.Bytes()
	testdb.Exec(t, s, "DELETE FROM accounts")
	if code, got := restore(t, a, "u", "", file); code != 200 {
		t.Fatal(code, got)
	}
	if after := testdb.One[string](t, s, read); after != before {
		t.Errorf("還原後 %s\n原本是 %s", after, before)
	}
}

// 從舊版升級的資料庫可能有 NaN 或無限大的金額（見 db/schema.upgraded），自己匯出的備份要還原得回來。
// 換到有檢查條件的資料庫時不能還原，要說明是哪一張表，不能只說伺服器錯誤。
func TestBundleWithOldAmounts(t *testing.T) {
	s := testdb.New(t)
	testapp.User(t, s, "u", "")
	a := testapp.New(t, s, testapp.Options{})
	const check = "ALTER TABLE recurring ADD CONSTRAINT recurring_amount_check CHECK (amount > 0 AND amount::text <> ALL (ARRAY['NaN', 'Infinity', '-Infinity']))"
	testdb.Exec(t, s, "ALTER TABLE recurring DROP CONSTRAINT IF EXISTS recurring_amount_check")
	testdb.Exec(t, s, "INSERT INTO recurring (id, user_id, type, amount, frequency, is_active) VALUES ('r', 'u', 'expense', 'Infinity', 'monthly', 0), ('n', 'u', 'expense', 'NaN', 'monthly', 0)")
	testdb.Exec(t, s, "INSERT INTO accounts (id, user_id, name) VALUES ('a', 'u', '現金')")
	file := a.Do("u", "GET", bundlePath, nil).Body.Bytes()
	clear := func() {
		testdb.Exec(t, s, "DELETE FROM recurring")
		testdb.Exec(t, s, "DELETE FROM accounts")
	}
	clear()
	const amounts = "SELECT string_agg(amount::text, ' ' ORDER BY id) FROM recurring"
	if code, got := restore(t, a, "u", "", file); code != 200 || testdb.One[string](t, s, amounts) != "NaN Infinity" {
		t.Errorf("自己匯出的備份還原不回來：%d %+v", code, got)
	}
	clear()
	testdb.Exec(t, s, check)
	if code, got := restore(t, a, "u", "", file); code != 400 || got.Error != "data/recurring.json 有一列內容不符合規定，沒有還原任何資料" || testdb.One[int](t, s, "SELECT count(*) FROM accounts") != 0 {
		t.Errorf("得到 %d %+v", code, got)
	}
}

// 分類刪除後預算依規定保留，畫面顯示「—」，還原時也要照樣保留。屬於別人的分類仍然略過，見 TestReferencesStayInLedger。
func TestBudgetOfDeletedCategory(t *testing.T) {
	s := testdb.New(t)
	testapp.User(t, s, "u", "")
	a := testapp.New(t, s, testapp.Options{})
	testdb.Exec(t, s, "INSERT INTO budgets (id, user_id, amount, category_id) VALUES ('b', 'u', 1, 'long-gone')")
	file := a.Do("u", "GET", bundlePath, nil).Body.Bytes()
	testdb.Exec(t, s, "DELETE FROM budgets")
	if code, got := restore(t, a, "u", "", file); code != 200 || testdb.One[string](t, s, "SELECT category_id FROM budgets") != "long-gone" {
		t.Errorf("預算沒有還原：%d %s", code, got.Message)
	}
}
