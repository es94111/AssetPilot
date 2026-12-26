package userdata_test

import (
	"bytes"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"net/http"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapp"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const bundlePath = "/api/account/data-bundle"

var photo, _ = base64.StdEncoding.DecodeString("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==")

const (
	photoID = "0123456789abcdef0123456789abcdef"
	photoTx = "fedcba9876543210fedcba9876543210"
)

// source 建立要備份的 source，每張表都有資料，另外加上不容易正確來回的內容與一張照片。
// 金額都是 JavaScript 數字放得下的，放不下的 Node 會失真，Go 另外處理，見 TestBundleKeepsNumbers。
func source(t *testing.T) (s *store.Store, photos string) {
	t.Helper()
	s, photos = testdb.New(t), t.TempDir()
	fill(t, s, "source")
	testdb.Exec(t, s, "UPDATE users SET token_version = 0") // 登入憑證要對得上
	testdb.Exec(t, s, `INSERT INTO transactions (id, user_id, type, amount, currency, original_amount, fx_rate, date, note, fx_fee, twd_amount, created_at, category_id) VALUES
		('`+photoTx+`', 'source', 'expense', 0.1, 'USD', 12345678901234.25, '32.125', '2026-02-28', E'🌕 引號" 反斜線\\ 換行\n<b>&\u2028', 0.0000001, 0.000001, 1798000000123, NULL),
		('big', 'source', 'income', 100000000000000000000, 'JPY', 0, '0.21', '2024-02-29', '', 1e21, NULL, NULL, 'categories-id-source'),
		('paid', 'source', 'expense', 120, 'TWD', 120, '1', '2026-03-01', '', 0, 120, 1, NULL)`)
	// 自動填入的識別碼有些指向不存在的資料，還原時會被清掉。改成真的有的，才能和 Node 逐列比對。
	testdb.Exec(t, s, `UPDATE transactions SET date = '2026-01-09', linked_id = 'big', account_id = 'accounts-id-source', transfer_to_account_id = 'accounts-id-source', category_id = 'categories-id-source',
		source_recurring_id = 'recurring-id-source', repayment_summary_id = 'credit_card_repayment_summaries-id-source' WHERE id = 'transactions-id-source'`)
	testdb.Exec(t, s, `UPDATE transactions SET linked_id = 'transactions-id-source' WHERE id = 'big'`)
	testdb.Exec(t, s, `UPDATE accounts SET linked_bank_id = 'accounts-id-source'`)
	testdb.Exec(t, s, `UPDATE credit_card_repayment_summaries SET from_account_id = 'accounts-id-source'`)
	testdb.Exec(t, s, `UPDATE recurring SET account_id = 'accounts-id-source', category_id = 'categories-id-source'`)
	testdb.Exec(t, s, `UPDATE budgets SET category_id = 'categories-id-source'`)
	if testdb.Legacy() {
		testdb.Exec(t, s, `UPDATE transactions SET to_account_id = 'accounts-id-source'`)
		testdb.Exec(t, s, `UPDATE invoice_imports SET carrier_id = 'invoice_carriers-id-source', transaction_id = 'transactions-id-source'`)
	} else {
		testdb.Exec(t, s, `UPDATE stocks SET account_id = 'accounts-id-source'`)
	}
	testdb.Exec(t, s, `UPDATE stock_dividends SET account_id = 'accounts-id-source'`)
	testdb.Exec(t, s, `UPDATE stock_recurring SET account_id = 'accounts-id-source'`)
	testdb.Exec(t, s, `UPDATE stock_transactions SET account_id = 'accounts-id-source', linked_dividend_id = 'stock_dividends-id-source', recurring_plan_id = 'stock_recurring-id-source'`)
	testdb.Exec(t, s, `UPDATE transaction_tag_links SET transaction_id = 'transactions-id-source', tag_id = 'transaction_tags-id-source'`)
	testdb.Exec(t, s, `UPDATE transaction_attachments SET transaction_id = 'transactions-id-source'`)
	testdb.Exec(t, s, `INSERT INTO expense_invoices (id, user_id, invoice_number, issue_date, issued_at, period, seller_name, seller_id, invoice_total, details_discount_total, transaction_id, bound_amount, allocation_method)
		VALUES ('inv', 'source', 'AB00000042', '2026-03-01', '', '', '店', '1', 120, '0.5', 'paid', 120, 'proportional'), ('same', 'source', 'AB00000099', '2026-03-02', '', '', '店', '1', 5, '0', NULL, NULL, 'manual')`)
	testdb.Exec(t, s, `INSERT INTO expense_invoice_items (id, user_id, invoice_id, position, name, subtotal, adjusted_subtotal, category_id) VALUES
		('item', 'source', 'inv', 0, '咖啡', '120', '119.5', 'categories-id-source'), ('same-item', 'source', 'same', 0, '茶', '5', '5', NULL)`)
	testdb.Exec(t, s, `INSERT INTO transaction_tags (id, user_id, name, name_key, created_at, updated_at) VALUES ('trip', 'source', '旅行', '旅行', 1, 1)`)
	testdb.Exec(t, s, `INSERT INTO transaction_tag_links (transaction_id, tag_id, user_id, created_at) VALUES ('paid', 'trip', 'source', 1)`)
	folder := filepath.Join(photos, "source", photoTx)
	if err := os.MkdirAll(folder, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(folder, "a.png"), photo, 0o600); err != nil {
		t.Fatal(err)
	}
	testdb.Exec(t, s, `INSERT INTO transaction_attachments (id, user_id, transaction_id, storage, local_path, filename, mime_type, byte_size, created_at)
		VALUES ($1, 'source', $2, 'local', $3, '收據.png', 'image/png', $4, 42)`, photoID, photoTx, "source/"+photoTx+"/a.png", len(photo))
	return s, photos
}

// target 建立要還原的對象，已經有一個同名的標籤和一張相同號碼的發票。
func target(t *testing.T) *store.Store {
	t.Helper()
	s := testdb.New(t)
	testapp.User(t, s, "target", "")
	testdb.Exec(t, s, `INSERT INTO transaction_tags (id, user_id, name, name_key, created_at, updated_at) VALUES ('mine', 'target', '旅行', '旅行', 9, 9)`)
	testdb.Exec(t, s, `INSERT INTO expense_invoices (id, user_id, invoice_number, issue_date, issued_at, period, seller_name, seller_id, invoice_total, allocation_method)
		VALUES ('mine', 'target', 'AB00000099', '2026-03-02', '', '', '', '', 5, 'manual')`)
	return s
}

// contents 是和登入、稽核無關的所有資料。Node 直接呼叫函式，不會寫入這三張表。
func contents(t *testing.T, s *store.Store) []string {
	t.Helper()
	return slices.DeleteFunc(dump(t, s), func(row string) bool {
		table, _, _ := strings.Cut(row, " ")
		return table == "login_sessions" || table == "data_operation_audit_log" || table == "ledger_audit_log"
	})
}

func same(t *testing.T, byGo, byNode *store.Store) {
	t.Helper()
	onlyGo, onlyNode := diff(contents(t, byGo), contents(t, byNode))
	if len(onlyGo)+len(onlyNode) > 0 {
		t.Errorf("只在 Go：\n%s\n只在 Node：\n%s", strings.Join(onlyGo, "\n"), strings.Join(onlyNode, "\n"))
	}
}

type restored struct {
	OK       bool                      `json:"ok"`
	Message  string                    `json:"message"`
	Error    string                    `json:"error"`
	PerTable map[string]map[string]int `json:"perTable"`
	Restored int                       `json:"attachmentsRestored"`
	Failed   int                       `json:"attachmentsFailed"`
}

func restore(t *testing.T, a *testapp.App, user, query string, body []byte) (int, restored) {
	t.Helper()
	w := a.Do(user, "POST", bundlePath+query, body)
	var out restored
	if err := json.Unmarshal(w.Body.Bytes(), &out); err != nil {
		t.Fatalf("%d %s", w.Code, w.Body)
	}
	return w.Code, out
}

// 同一份資料由 Node 和 Go 各匯出一次，兩個檔案逐位元組相同。
// 接著 Node 的檔案由 Go 還原、Go 的檔案由 Node 還原，結果的每張表與照片都要相同。
func TestBundleBothWays(t *testing.T) {
	t.Parallel()
	s, photos := source(t)
	fromNode := filepath.Join(t.TempDir(), "node.zip")
	exported := node(t, s, photos, step{Action: "export", UserID: "source", File: fromNode})[0]
	if exported.Error != "" {
		t.Fatal(exported.Error)
	}
	nodeZip, err := os.ReadFile(fromNode)
	if err != nil {
		t.Fatal(err)
	}
	a := testapp.New(t, s, testapp.Options{Env: map[string]string{"TRANSACTION_PHOTO_LOCAL_DIR": photos}})
	w := a.Do("source", "GET", bundlePath, nil)
	if w.Code != 200 || w.Header().Get("Content-Disposition") != `attachment; filename="`+exported.Filename+`"` || w.Header().Get("Content-Type") != "application/zip" {
		t.Fatalf("%d %v，Node 的檔名是 %s", w.Code, w.Header(), exported.Filename)
	}
	goZip := w.Body.Bytes()
	compareZips(t, goZip, nodeZip)
	if got, want := testdb.One[string](t, s, "SELECT metadata FROM data_operation_audit_log WHERE action = 'export_data_bundle'"), fmt.Sprintf(`{"byteSize":%d,"filename":%q,"rows":`, len(goZip), exported.Filename); !strings.HasPrefix(got, want) {
		t.Errorf("稽核內容 %s，開頭應為 %s", got, want)
	}

	byGo, byNode, goPhotos, nodePhotos := target(t), target(t), t.TempDir(), t.TempDir()
	fromGo := filepath.Join(t.TempDir(), "go.zip")
	if err := os.WriteFile(fromGo, goZip, 0o600); err != nil {
		t.Fatal(err)
	}
	done := make(chan nodeResult, 1)
	go func() {
		done <- node(t, byNode, nodePhotos, step{Action: "restore", UserID: "target", File: fromGo}, step{Action: "restore", UserID: "target", File: fromGo})[0]
	}()
	node(t, byGo, goPhotos) // 只執行 initDB()，兩邊的起點才相同
	b := testapp.New(t, byGo, testapp.Options{Env: map[string]string{"TRANSACTION_PHOTO_LOCAL_DIR": goPhotos}})
	code, got := restore(t, b, "target", "", nodeZip)
	want := <-done
	if code != 200 || want.Error != "" || fmt.Sprint(got.PerTable) != fmt.Sprint(want.PerTable) || got.Restored != 1 || want.Restored != 1 || got.Failed != want.Failed {
		t.Fatalf("Go   %d %+v\nNode %+v", code, got, want)
	}
	if got.PerTable["transactions"]["inserted"] != 4 || got.PerTable["transaction_tags"]["skipped"] != 1 || got.PerTable["expense_invoices"]["skipped"] != 1 || got.PerTable["expense_invoice_items"]["skipped"] != 1 {
		t.Errorf("還原筆數 %+v", got.PerTable)
	}
	if code, again := restore(t, b, "target", "", nodeZip); code != 200 || !strings.HasPrefix(again.Message, "還原完成：新增 0 筆、略過 ") {
		t.Errorf("再還原一次 %d %+v", code, again)
	}
	same(t, byGo, byNode)
	if tag := testdb.One[string](t, byGo, "SELECT tag_id FROM transaction_tag_links WHERE transaction_id = 'paid'"); tag != "mine" {
		t.Errorf("連結應改指向目前同名的標籤，得到 %s", tag)
	}
	for _, folder := range []string{goPhotos, nodePhotos} {
		files, _ := filepath.Glob(filepath.Join(folder, "target", photoTx, "*"))
		if len(files) != 1 {
			t.Fatalf("%s 應該只有一張照片，得到 %v", folder, files)
		}
		if body, err := os.ReadFile(files[0]); err != nil || !bytes.Equal(body, photo) {
			t.Errorf("照片內容不同（%v）", err)
		}
	}

	// 還原到另一位使用者之後，再由兩邊各匯出一次，仍要相同。
	again := filepath.Join(t.TempDir(), "again.zip")
	node(t, byGo, goPhotos, step{Action: "export", UserID: "target", File: again})
	nodeZip, err = os.ReadFile(again)
	if err != nil {
		t.Fatal(err)
	}
	compareZips(t, b.Do("target", "GET", bundlePath, nil).Body.Bytes(), nodeZip)
}

func TestBundleHandler(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	for _, id := range []string{"owner", "member", "stranger"} {
		testapp.User(t, s, id, "")
	}
	testdb.Exec(t, s, "INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, is_shared, created_at, updated_at) VALUES ('l', '家', 'owner', 'ledger-data:l', 1, 0, 0)")
	testdb.Exec(t, s, "INSERT INTO ledger_members (ledger_id, user_id, role) VALUES ('l', 'owner', 'owner'), ('l', 'member', 'editor')")
	testdb.Exec(t, s, "INSERT INTO accounts (id, user_id, name) VALUES ('a', 'ledger-data:l', '共用現金')")
	a := testapp.New(t, s, testapp.Options{})
	if w := a.Do("", "GET", bundlePath, nil); w.Code != 401 {
		t.Errorf("沒有登入得到 %d", w.Code)
	}
	const notOwner, noAccess = "只有共享帳本的擁有者可以備份或還原此帳本", "找不到帳本或沒有存取權"
	a.Want("member", "GET", bundlePath+"?ledgerId=l", nil, 500, `{"error":"完整備份匯出失敗","message":"`+notOwner+`"}`)
	a.Want("stranger", "GET", bundlePath+"?ledgerId=l", nil, 500, `{"error":"完整備份匯出失敗","message":"`+noAccess+`"}`)
	a.Want("owner", "POST", bundlePath, nil, 400, reject("請選擇要還原的備份檔"))
	a.Want("member", "POST", bundlePath+"?ledgerId=l", []byte("x"), 400, reject(notOwner))
	a.Want("stranger", "POST", bundlePath+"?ledgerId=l", []byte("x"), 400, reject(noAccess))
	a.Want("owner", "POST", bundlePath, []byte("x"), 400, reject("無法讀取 ZIP 檔，請確認上傳的是未損毀的備份檔"))
	if got := query(t, s, "SELECT user_id || ' ' || result || ' ' || metadata FROM data_operation_audit_log WHERE action = 'restore_data_bundle' AND user_id = 'member'"); len(got) != 1 ||
		got[0] != `member failed {"failure_reason":"`+notOwner+`"}` {
		t.Errorf("稽核內容 %q", got)
	}

	w := a.Do("owner", "GET", bundlePath, nil, "X-Ledger-Id", "l")
	if w.Code != 200 || !strings.HasPrefix(w.Header().Get("Content-Disposition"), `attachment; filename="assetpilot-backup-ledger-d-`) {
		t.Fatalf("%d %v", w.Code, w.Header())
	}
	testdb.Exec(t, s, "DELETE FROM accounts")
	if code, got := restore(t, a, "owner", "?ledgerId=l", w.Body.Bytes()); code != 200 || !got.OK || got.Message != "還原完成：新增 1 筆、略過 0 筆已存在資料、還原圖片 0 張" {
		t.Errorf("%d %+v", code, got)
	}
	if owner := testdb.One[string](t, s, "SELECT user_id FROM accounts WHERE id = 'a'"); owner != "ledger-data:l" {
		t.Errorf("還原到 %s", owner)
	}
	if got := testdb.One[string](t, s, "SELECT metadata FROM data_operation_audit_log WHERE action = 'restore_data_bundle' AND result = 'success'"); got != fmt.Sprintf(`{"byteSize":%d,"imported":1,"skipped":0}`, w.Body.Len()) {
		t.Errorf("稽核內容 %s", got)
	}
}

// 照片讀不到時檔案照樣給，但要說少了幾張，才不會以為備份是完整的。
func TestMissingPhotosAreReported(t *testing.T) {
	t.Parallel()
	const header = "X-AssetPilot-Missing-Photos"
	s, photos := source(t)
	testdb.Exec(t, s, "DELETE FROM transaction_attachments WHERE id <> $1", photoID) // 其他的本來就沒有檔案
	a := testapp.New(t, s, testapp.Options{Env: map[string]string{"TRANSACTION_PHOTO_LOCAL_DIR": photos}})
	if w := a.Do("source", "GET", bundlePath, nil); w.Code != 200 || w.Header().Get(header) != "" {
		t.Errorf("照片都在時得到 %d %q", w.Code, w.Header().Get(header))
	}
	if err := os.Remove(filepath.Join(photos, "source", photoTx, "a.png")); err != nil {
		t.Fatal(err)
	}
	if w := a.Do("source", "GET", bundlePath, nil); w.Code != 200 || w.Header().Get(header) != "1" {
		t.Errorf("少一張照片時得到 %d %q", w.Code, w.Header().Get(header))
	}
}

// 20 個伺服器同時還原同一份備份，全部成功，每一列只新增一次。
// 同一個伺服器會自己排隊，所以要用各自獨立的伺服器，才測得到資料庫的鎖。
func TestRestoreTogether(t *testing.T) {
	t.Parallel()
	from, photos := source(t)
	a := testapp.New(t, from, testapp.Options{Env: map[string]string{"TRANSACTION_PHOTO_LOCAL_DIR": photos}})
	body := a.Do("source", "GET", bundlePath, nil).Body.Bytes()
	testapp.LockCases(t, "accounts", func(t *testing.T, s *store.Store, locked bool, send testapp.Send) {
		testapp.User(t, s, "target", "")
		folder := t.TempDir()
		var servers [testdb.Workers]*testapp.App
		requests := map[*http.Request]*testapp.App{}
		responses := send(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { requests[r].Handler.ServeHTTP(w, r) }), func(i int) *http.Request {
			servers[i] = testapp.New(t, s, testapp.Options{Env: map[string]string{"TRANSACTION_PHOTO_LOCAL_DIR": folder}})
			r := servers[i].Request("target", "POST", bundlePath, body)
			requests[r] = servers[i]
			return r
		})
		codes := testdb.Statuses(responses)
		if !locked {
			if codes[400] == 0 {
				t.Errorf("對照組應該因為重複新增而失敗：%v", codes)
			}
			return
		}
		inserted, photos := 0, 0
		for _, w := range responses {
			var got restored
			_ = json.Unmarshal(w.Body.Bytes(), &got)
			inserted += got.PerTable["transactions"]["inserted"]
			photos += got.Restored
		}
		if codes[200] != testdb.Workers || inserted != 4 || photos != 1 {
			t.Errorf("回應 %v，共新增 %d 筆交易、%d 張照片", codes, inserted, photos)
		}
		if files, _ := filepath.Glob(filepath.Join(folder, "target", photoTx, "*")); len(files) != 1 {
			t.Errorf("照片檔 %v", files)
		}
	})
}

// 同一個伺服器收到 20 份還原時依序處理，等得到順位的都成功。
func TestRestoreTakesTurns(t *testing.T) {
	t.Parallel()
	s := testdb.NewSize(t, testdb.Workers)
	for i := range 4 {
		testapp.User(t, s, fmt.Sprint("u", i), "")
	}
	a := testapp.New(t, s, testapp.Options{})
	testdb.Warm(t, s, testdb.Workers)
	body := makeZip(t, entry{"manifest.json", manifest}, entry{"data/exchange_rates.json", `[{"currency":"USD","rate_to_twd":"32"}]`})
	responses := testdb.Contend(t, s, a.Handler, func(i int) *http.Request {
		return a.Request(fmt.Sprint("u", i%4), "POST", bundlePath, body)
	})
	if codes := testdb.Statuses(responses); codes[200] != testdb.Workers {
		t.Errorf("回應 %v", codes)
	}
	if n := testdb.One[int](t, s, "SELECT count(*) FROM exchange_rates"); n != 4 {
		t.Errorf("新增了 %d 筆", n)
	}
}
