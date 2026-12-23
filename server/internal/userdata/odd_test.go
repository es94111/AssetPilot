package userdata_test

import (
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapp"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const manifest = `{"format":"assetpilot-user-bundle","version":1}`

type oddCase struct {
	name, ledger string
	body         []byte
}

// oddBundles 是損壞、被竄改或較舊的備份檔。依序還原到同一個資料庫，後面的案例會用到前面的資料。
func oddBundles(t *testing.T) (cases []oddCase) {
	t.Helper()
	add := func(name string, entries ...entry) {
		cases = append(cases, oddCase{name: name, body: makeZip(t, entries...)})
	}
	data := func(name, table, rows string) {
		add(name, entry{"manifest.json", manifest}, entry{"data/" + table + ".json", rows})
	}

	cases = append(cases, oddCase{name: "不是 ZIP", body: []byte("PK\x03\x04broken")})
	add("空的 ZIP")
	add("manifest 是陣列", entry{"manifest.json", "[]"})
	add("manifest 壞掉", entry{"manifest.json", "{"})
	add("格式不符", entry{"manifest.json", `{"format":"other","version":1}`})
	add("版本較新", entry{"manifest.json", `{"format":"assetpilot-user-bundle","version":"2"}`})
	add("版本不是數字", entry{"manifest.json", `{"format":"assetpilot-user-bundle","version":"x"}`})
	add("沒有版本、同名檔案取最後一個", entry{"manifest.json", "{}"}, entry{"manifest.json", `{"format":"x","format":"assetpilot-user-bundle"}`})
	stored := makeZip(t, entry{"manifest.json", manifest}, entry{"data/accounts.json", "[]"})
	stored[len(stored)/4] ^= 0xff
	cases = append(cases, oddCase{name: "內容損毀", body: stored})
	data("資料表壞掉", "accounts", `[{"id":`)
	data("資料表不是陣列", "accounts", `{"id":"x"}`)
	data("略過不是物件的內容", "accounts", `[null, 1, "x", [], true]`)
	data("欄位名稱含有 SQL", "accounts", `[{"id":"evil","name":"x","note) VALUES ('1','2','3'); --":"x"}]`)
	data("前面的列也要還原", "accounts", `[{"id":"half","name":"x"},{"id":"evil","name":"x","a b":"x"}]`)
	data("沒有這個欄位", "accounts", `[{"id":"nocolumn","name":"x","missing":1}]`)
	data("缺少識別碼", "accounts", `[{"name":"x"}]`)
	data("只有舊欄位、擁有者一律改成自己", "accounts", `[{"id":"a1","name":"現金","user_id":"friend"},{"id":"a1","name":"重複"},{"id":"a2","name":"數字文字","initial_balance":"12.50","sort_order":3,"exclude_from_total":1}]`)
	data("布林值寫進整數欄位", "accounts", `[{"id":"a3","name":"x","is_active":false}]`)
	data("識別碼屬於別人", "accounts", `[{"id":"friends","name":"搶走"}]`)
	data("舊版發票", "invoice_carriers", `[{"id":"c"}]`)
	data("舊版發票沒有資料", "invoice_imports", `[]`)
	data("分類", "categories", `[{"id":"food","name":"餐飲","type":"expense"},{"id":"pay","name":"薪水","type":"income"}]`)
	data("分類的類型不對", "categories", `[{"id":"bad","name":"x","type":"other"}]`)
	data("兩個欄位的主鍵", "exchange_rates", `[{"currency":"USD","rate_to_twd":"32"},{"currency":"USD","rate_to_twd":"33"},{"currency":"JPY","rate_to_twd":0.21}]`)
	data("只有擁有者的主鍵", "user_settings", `[{"default_currency":"USD"},{"default_currency":"JPY"}]`)
	data("交易", "transactions", `[
		{"id":"t1","type":"expense","amount":100,"currency":"TWD","date":"2026-01-01"},
		{"id":"t2","type":"expense","amount":50,"currency":"TWD","date":"2026-01-02"},
		{"id":"t3","type":"expense","amount":1e2,"currency":"USD","date":"2026-01-01"},
		{"id":"t4","type":"income","amount":100,"currency":"TWD","date":"2026-01-01"}]`)
	invoice := func(id, number string, more string) string {
		return fmt.Sprintf(`{"id":%q,"invoice_number":%q,"issue_date":"2026-02-01","issued_at":"","period":"","seller_name":"","seller_id":"","invoice_total":100,"allocation_method":"manual"%s}`, id, number, more)
	}
	data("發票", "expense_invoices", "["+
		invoice("i1", "A1", `,"transaction_id":"t1","bound_amount":100,"details_discount_total":"1.5"`)+","+
		invoice("i2", "A2", `,"transaction_id":"t1","bound_amount":100,"details_discount_total":5`)+","+ // 已被 i1 使用
		invoice("i3", "A3", `,"transaction_id":"t3","bound_amount":100,"details_discount_total":"-1"`)+","+ // 外幣
		invoice("i4", "A4", `,"transaction_id":"t4","bound_amount":100,"details_discount_total":"1."`)+","+ // 收入
		invoice("i5", "A5", `,"transaction_id":"absent","bound_amount":100`)+","+
		invoice("i6", "A1", "")+"]") // 號碼重複
	data("發票的交易識別碼是空白", "expense_invoices", "["+invoice("i7", "A7", `,"transaction_id":"","bound_amount":3`)+"]")
	item := func(id, invoice, position, more string) string {
		return fmt.Sprintf(`{"id":%q,"invoice_id":%q,"position":%s,"name":"x"%s}`, id, invoice, position, more)
	}
	data("發票品項", "expense_invoice_items", "["+
		item("m1", "i1", "0", `,"subtotal":"1.25","adjusted_subtotal":"0","category_id":"food"`)+","+
		item("m2", "i1", "0", `,"subtotal":"1","adjusted_subtotal":"1"`)+","+ // 順序重複
		item("m3", "i1", `"1"`, `,"subtotal":1,"adjusted_subtotal":null,"category_id":"pay"`)+","+ // 收入分類
		item("m4", "i6", "0", `,"subtotal":"1","adjusted_subtotal":"1"`)+","+ // 發票被略過
		item("m5", "i1", "2", `,"category_id":"absent"`)+"]")
	data("發票品項的順序不是整數", "expense_invoice_items", "["+item("m6", "i1", "1.5", `,"subtotal":"1","adjusted_subtotal":"1"`)+"]")
	tag := func(id, name, more string) string {
		return fmt.Sprintf(`{"id":%q,"name":%q,"created_at":1,"updated_at":1%s}`, id, name, more)
	}
	add("標籤與連結", entry{"manifest.json", manifest},
		entry{"data/transaction_tags.json", "[" + tag("g1", " Ｔrip  2026 ", "") + "," + tag("g2", "TRIP 2026", `,"name_key":""`) + "," + tag("g3", "別的", `,"name_key":"other"`) + "]"},
		entry{"data/transaction_tag_links.json", `[{"transaction_id":"t1","tag_id":"g1","created_at":1},{"transaction_id":"t1","tag_id":"g2","created_at":2},
			{"transaction_id":"t2","tag_id":"g2","created_at":3},{"transaction_id":"t2","tag_id":"absent","created_at":4},{"transaction_id":"t2","tag_id":"friends-tag","created_at":5}]`})
	upload := func(id, tx string) string {
		return fmt.Sprintf(`{"id":%q,"transaction_id":%q,"filename":"../a b.PNG","mime_type":"text/html","created_at":"7"}`, id, tx)
	}
	add("照片", entry{"manifest.json", manifest},
		entry{"data/transaction_attachments.json", "[" + upload(photoID, photoTx) + "," + upload("../../x", photoTx) + "," + upload("11111111111111111111111111111111", "../../../x") + "," +
			upload("22222222222222222222222222222222", photoTx) + "," + upload("33333333333333333333333333333333", photoTx) + "," + upload(photoID, photoTx) + `,{"filename":"x"},null]`},
		entry{"attachments/" + photoID, string(photo)}, entry{"attachments/../../x", string(photo)}, entry{"attachments/11111111111111111111111111111111", string(photo)},
		entry{"attachments/33333333333333333333333333333333", "<svg/>"})
	shared := makeZip(t, entry{"manifest.json", manifest}, entry{"data/accounts.json", `[{"id":"s1","name":"共用"}]`}, entry{"data/expense_invoices.json", "[" + invoice("s2", "S1", "") + "]"},
		entry{"data/expense_invoice_items.json", "[" + item("s3", "s2", "0", "") + "]"})
	for name, ledger := range map[string]string{"共用帳本": "mine", "別人的共用帳本": "theirs", "沒有參加的帳本": "hidden", "不存在的帳本": "none"} {
		cases = append(cases, oddCase{name, ledger, shared})
	}
	return cases
}

func oddTarget(t *testing.T) *store.Store {
	t.Helper()
	s := testdb.New(t)
	testapp.User(t, s, "target", "")
	testapp.User(t, s, "friend", "")
	testdb.Exec(t, s, "INSERT INTO accounts (id, user_id, name) VALUES ('friends', 'friend', '朋友的帳戶')")
	testdb.Exec(t, s, "INSERT INTO transaction_tags (id, user_id, name, name_key, created_at, updated_at) VALUES ('friends-tag', 'friend', 'x', 'x', 1, 1)")
	testdb.Exec(t, s, `INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, is_shared, created_at, updated_at) VALUES
		('mine', '', 'target', 'data:mine', 1, 0, 0), ('theirs', '', 'friend', 'data:theirs', 1, 0, 0), ('hidden', '', 'friend', 'data:hidden', 1, 0, 0)`)
	testdb.Exec(t, s, "INSERT INTO ledger_members (ledger_id, user_id, role) VALUES ('mine', 'target', 'owner'), ('theirs', 'friend', 'owner'), ('theirs', 'target', 'editor'), ('hidden', 'friend', 'owner')")
	return s
}

// 每一份異常的備份都由 Node 和 Go 各還原一次，錯誤文字、各表筆數與最後的資料都要相同。
func TestOddBundlesMatchNode(t *testing.T) {
	t.Parallel()
	byGo, byNode, folder := oddTarget(t), oddTarget(t), t.TempDir()
	cases := oddBundles(t)
	steps := make([]step, len(cases))
	for i, c := range cases {
		steps[i] = step{Action: "restore", UserID: "target", LedgerID: c.ledger, File: filepath.Join(folder, fmt.Sprintf("%d.zip", i))}
		if err := os.WriteFile(steps[i].File, c.body, 0o600); err != nil {
			t.Fatal(err)
		}
	}
	done := make(chan []nodeResult, 1)
	go func() { done <- node(t, byNode, t.TempDir(), steps...) }()
	node(t, byGo, t.TempDir()) // 只執行 initDB()，兩邊的起點才相同
	a := testapp.New(t, byGo, testapp.Options{})
	want := <-done
	var broken []string // 資料庫拒絕的內容。其他案例要走完全程，才算有測到
	for i, c := range cases {
		code, got := restore(t, a, "target", "?ledgerId="+c.ledger, c.body)
		switch node := want[i]; {
		case node.Known: // 使用者看得懂的錯誤，文字要相同
			if code != 400 || got.Error != node.Error {
				t.Errorf("%s\nGo   %d %s\nNode 400 %s", c.name, code, got.Error, node.Error)
			}
		case node.Error != "":
			broken = append(broken, c.name)
			if code != 500 {
				t.Errorf("%s\nGo   %d %+v\nNode 500 %s", c.name, code, got, node.Error)
			}
		case code != 200 || fmt.Sprint(got.PerTable) != fmt.Sprint(node.PerTable) || got.Restored != node.Restored || got.Failed != node.Failed:
			t.Errorf("%s\nGo   %d %+v\nNode 200 %+v", c.name, code, got, node)
		}
	}
	if want := []string{"沒有這個欄位", "缺少識別碼", "布林值寫進整數欄位", "分類的類型不對", "發票的交易識別碼是空白", "發票品項的順序不是整數"}; !slices.Equal(broken, want) {
		t.Errorf("資料庫拒絕的案例是 %q，應為 %q", broken, want)
	}
	same(t, byGo, byNode)
}
