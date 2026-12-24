package imports

import (
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 不會匯入的列不建立分類與帳戶，2 月 31 日也算錯誤。可以匯入的列照常建立。
func TestAutoCreateSkipsRejectedRows(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "u1")
	got := send(t, newDeps(s), "transactions", "u1", `{"autoCreate":true,"rows":[
		{"date":"2026-02-31","type":"支出","amount":1,"category":"壞日期","account":"壞日期帳戶"},
		{"date":"2026-02-28","type":"支出","amount":0,"category":"壞金額","account":"壞金額帳戶"},
		{"date":"2026-02-28","type":"轉帳","amount":1,"category":"壞類型","account":"壞類型帳戶"},
		{"date":"2026-02-28","type":"支出","amount":1,"category":"午餐","account":"錢包"},
		{"date":"2026-02-28","type":"轉出","amount":1,"category":"不建立","account":"錢包","transferToAccount":"存款"}]}`)
	if got.Status != 200 {
		t.Fatalf("%+v", got)
	}
	names := testdb.One[string](t, s, `SELECT concat_ws('|', (SELECT string_agg(name, ',' ORDER BY name) FROM categories WHERE user_id = 'u1'),
		(SELECT string_agg(name, ',' ORDER BY name) FROM accounts WHERE user_id = 'u1'), (SELECT count(*) FROM transactions WHERE user_id = 'u1'))`)
	if names != "午餐|存款,錢包|2" {
		t.Errorf("建立了 %s\n%+v", names, got)
	}
}

// 同一份檔案裡重複的帳戶名稱只建立第一個。
func TestDuplicateAccountsInFile(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "u1")
	got := send(t, newDeps(s), "accounts", "u1", `{"rows":[{"name":"錢包","initialBalance":1},{"name":" 錢包 ","initialBalance":2},{"name":"存款","linkedBankName":"錢包"}]}`)
	if got.Status != 200 {
		t.Fatalf("%+v", got)
	}
	if rows := testdb.One[string](t, s, "SELECT string_agg(name || initial_balance, ',' ORDER BY initial_balance DESC) FROM accounts WHERE user_id = 'u1'"); rows != "錢包1,存款0" {
		t.Errorf("帳戶是 %s\n%+v", rows, got)
	}
}
