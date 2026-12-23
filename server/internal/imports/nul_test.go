package imports

import (
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 損壞的檔案可能含空字元，資料庫存不下。說明是哪一列，不帶出資料庫的英文訊息，也不寫入任何資料。
func TestNulCharacter(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "u")
	for kind, body := range map[string]string{
		"transactions": `{"autoCreate":true,"rows":[{"日期":"2026-01-01","類型":"支出","金額":"1","分類":"餐飲"},{"日期":"2026-01-01","類型":"支出","金額":"1","備註":"a\u0000b"}]}`,
		"accounts":     `{"rows":[{"帳戶名稱":"好的"},{"帳戶名稱":"a\u0000b"}]}`,
		"categories":   `{"rows":[{"類型":"支出","分類名稱":"好的"},{"類型":"支出","分類名稱":"a","a\u0000b":""}]}`,
	} {
		got := send(t, newDeps(s), kind, "u", body)
		if got.Status != 400 || got.Body["error"] != "第 3 列含有空字元，檔案可能已經損壞。請用試算表重新另存成 CSV，再匯入一次" {
			t.Errorf("%s 得到 %d %v", kind, got.Status, got.Body)
		}
		if n := testdb.One[int](t, s, "SELECT count(*) FROM "+kind); n != 0 {
			t.Errorf("%s 寫入了 %d 筆", kind, n)
		}
	}
	// 文字「\\u0000」不是空字元，照樣匯入。
	if got := send(t, newDeps(s), "transactions", "u", `{"rows":[{"日期":"2026-01-01","類型":"支出","金額":"1","備註":"\\u0000"}]}`); got.Body["imported"] != 1.0 {
		t.Errorf("得到 %v", got.Body)
	}
}
