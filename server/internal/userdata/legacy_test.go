package userdata_test

import (
	"fmt"
	"os"
	"path/filepath"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapp"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 前兩張表只有舊結構才有。stocks.updated_at 在舊結構是文字，內容是毫秒數。
func init() {
	fixed["invoice_carriers.status"], fixed["invoice_imports.status"] = "active", "draft"
	fixed["stocks.updated_at"] = "1766548800123"
}

// person 在 s 建立一位每張表都有資料的使用者，識別碼都指向真的有的資料。
func person(t *testing.T, s *store.Store) {
	t.Helper()
	fill(t, s, "source")
	testdb.Exec(t, s, "UPDATE users SET token_version = 0")
	// 只有舊結構才有這一欄。v7 會清掉不屬於自己的帳戶，v6 照存，所以要指向真的有的帳戶才能比較。
	if testdb.One[bool](t, s, "SELECT EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = 'transactions'::regclass AND attname = 'to_account_id')") {
		testdb.Exec(t, s, "UPDATE transactions SET to_account_id = 'accounts-id-source'")
	}
	for _, sql := range []string{
		`UPDATE transactions SET date = '2026-01-09', linked_id = '', account_id = 'accounts-id-source', transfer_to_account_id = 'accounts-id-source', category_id = 'categories-id-source',
			source_recurring_id = 'recurring-id-source', repayment_summary_id = 'credit_card_repayment_summaries-id-source'`,
		`UPDATE accounts SET linked_bank_id = 'accounts-id-source'`,
		`UPDATE credit_card_repayment_summaries SET from_account_id = 'accounts-id-source'`,
		`UPDATE recurring SET account_id = 'accounts-id-source', category_id = 'categories-id-source'`,
		`UPDATE budgets SET category_id = 'categories-id-source'`,
		`UPDATE stock_dividends SET account_id = 'accounts-id-source'`,
		`UPDATE stock_recurring SET account_id = 'accounts-id-source'`,
		`UPDATE stock_transactions SET account_id = 'accounts-id-source', linked_dividend_id = 'stock_dividends-id-source', recurring_plan_id = 'stock_recurring-id-source'`,
		`UPDATE transaction_tag_links SET transaction_id = 'transactions-id-source', tag_id = 'transaction_tags-id-source'`,
		`DELETE FROM transaction_attachments`,
		// 沒有帳戶的交易：舊結構只能是空字串，全新的結構是 NULL。
		`INSERT INTO transactions (id, user_id, type, amount, currency, date, updated_at, created_at, account_id)
			SELECT 'no-account', 'source', 'expense', 12.5, 'TWD', '2026-02-01', 1, 1, (SELECT '' FROM pg_attribute WHERE attrelid = 'transactions'::regclass AND attname = 'account_id' AND attnotnull)`,
	} {
		testdb.Exec(t, s, sql)
	}
}

// 個人資料包在正式站的舊結構上，匯出和 v6 相同，還原的結果也和 v6 相同。
func TestLegacyBundleBothWays(t *testing.T) {
	t.Parallel()
	s, photos := testdb.NewLegacy(t, 5), t.TempDir()
	person(t, s)
	file := filepath.Join(t.TempDir(), "node.zip")
	if out := node(t, s, photos, step{Action: "export", UserID: "source", File: file})[0]; out.Error != "" {
		t.Fatal(out.Error)
	}
	nodeZip, err := os.ReadFile(file)
	if err != nil {
		t.Fatal(err)
	}
	a := testapp.New(t, s, testapp.Options{Env: map[string]string{"TRANSACTION_PHOTO_LOCAL_DIR": photos}})
	w := a.Do("source", "GET", bundlePath, nil)
	if w.Code != 200 {
		t.Fatal(w.Code, w.Body)
	}
	compareZips(t, w.Body.Bytes(), nodeZip)

	byGo, byNode := testdb.NewLegacy(t, 5), testdb.NewLegacy(t, 5)
	testapp.User(t, byGo, "target", "")
	testapp.User(t, byNode, "target", "")
	node(t, byGo, photos)
	want := node(t, byNode, photos, step{Action: "restore", UserID: "target", File: file})[0]
	code, got := restore(t, testapp.New(t, byGo, testapp.Options{}), "target", "", nodeZip)
	if code != 200 || want.Error != "" || fmt.Sprint(got.PerTable) != fmt.Sprint(want.PerTable) {
		t.Fatalf("Go   %d %+v\nNode %+v", code, got, want)
	}
	same(t, byGo, byNode)
}

// 兩種結構之間互相搬移個人資料包，每一筆都要還原。
func TestBundleBetweenStructures(t *testing.T) {
	t.Parallel()
	for name, open := range map[string][2]func() *store.Store{
		"舊結構到全新的結構": {func() *store.Store { return testdb.NewLegacy(t, 5) }, func() *store.Store { return testdb.NewFresh(t) }},
		"全新的結構到舊結構": {func() *store.Store { return testdb.NewFresh(t) }, func() *store.Store { return testdb.NewLegacy(t, 5) }},
	} {
		from, to := open[0](), open[1]()
		person(t, from)
		if name == "舊結構到全新的結構" { // 有舊版雲端發票時整份拒絕，和 v6 相同
			testdb.Exec(t, from, "DELETE FROM invoice_imports")
			testdb.Exec(t, from, "DELETE FROM invoice_carriers")
		}
		w := testapp.New(t, from, testapp.Options{}).Do("source", "GET", bundlePath, nil)
		if w.Code != 200 {
			t.Fatal(name, w.Code, w.Body)
		}
		testapp.User(t, to, "target", "")
		code, got := restore(t, testapp.New(t, to, testapp.Options{}), "target", "", w.Body.Bytes())
		if code != 200 {
			t.Fatal(name, code, got)
		}
		for table, n := range got.PerTable {
			if n["skipped"] != 0 || n["failed"] != 0 {
				t.Errorf("%s：%s %v", name, table, n)
			}
		}
		if n := testdb.One[int](t, to, "SELECT count(*) FROM transactions WHERE user_id = 'target'"); n != 2 {
			t.Errorf("%s：還原了 %d 筆交易，應為 2 筆", name, n)
		}
	}
}
