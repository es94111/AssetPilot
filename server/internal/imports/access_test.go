package imports

import (
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 共用帳本：只能檢視的人三種匯入都要被拒絕，可以編輯的人寫入帳本而不是自己的資料，外人看不到帳本。
func TestSharedLedgerRoles(t *testing.T) {
	for role, want := range map[string]int{"viewer": 403, "editor": 200, "": 404} {
		t.Run(role, func(t *testing.T) {
			s := testdb.New(t)
			testdb.User(t, s, "yi")
			testdb.User(t, s, "jia")
			testdb.User(t, s, "shared-data")
			testdb.Exec(t, s, `INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, timezone, is_shared, created_at) VALUES ('shared', '家庭', 'yi', 'shared-data', 'Asia/Taipei', 1, 1)`)
			testdb.Exec(t, s, "INSERT INTO ledger_members (ledger_id, user_id, role) VALUES ('shared', 'yi', 'owner')")
			if role != "" {
				testdb.Exec(t, s, "INSERT INTO ledger_members (ledger_id, user_id, role) VALUES ('shared', 'jia', $1)", role)
			}
			a := testapi.New(t, s, func(_ *httpapi.Router, d *core.Deps) {
				d.Audit = audit.New(audit.Options{Store: s, Env: d.Env, Now: d.Now, Log: d.Log})
			}, Register)
			for kind, body := range map[string]string{
				"accounts":     `{"rows":[{"帳戶名稱":"新"}]}`,
				"categories":   `{"rows":[{"類型":"支出","分類名稱":"新"}]}`,
				"transactions": `{"autoCreate":true,"rows":[{"日期":"2026-01-01","類型":"支出","金額":"1","帳戶":"錢包"}]}`,
			} {
				w := a.Do("jia", "POST", "/api/"+kind+"/import", body, "X-Ledger-Id", "shared")
				if w.Code != want && !(role == "" && w.Code == 403) {
					t.Errorf("%s 得到 %d %s", kind, w.Code, w.Body)
				}
				if n := testdb.One[int](t, s, "SELECT count(*) FROM "+kind+" WHERE user_id = 'jia'"); n != 0 {
					t.Errorf("%s 寫到自己的資料", kind)
				}
				if n := testdb.One[int](t, s, "SELECT count(*) FROM "+kind+" WHERE user_id = 'shared-data'"); (n > 0) != (want == 200) {
					t.Errorf("%s 帳本裡有 %d 列", kind, n)
				}
			}
		})
	}
}

// 檔案填別人的識別碼、帳戶名稱、分類與交易內容，都不能連到或改到別人的資料，回應也不能出現別人的內容。
func TestOthersAreUntouched(t *testing.T) {
	s := testdb.New(t)
	seed(t, s, "other")
	testdb.User(t, s, "me")
	testdb.Exec(t, s, `INSERT INTO transactions (id, user_id, type, amount, original_amount, currency, date, account_id, transfer_to_account_id, note, created_at, updated_at) VALUES
		('oo', 'other', 'transfer_out', 77, 77, 'TWD', '2026-01-02', 'othera1', 'othera2', '秘密', 1, 1), ('of', 'other', 'expense', 320, 10, 'USD', '2026-01-02', 'othera1', '', '秘密', 1, 1)`)
	before := strings.Join(snapshot(t, s, "other"), "\n")
	got := send(t, newDeps(s), "transactions", "me", fileBody(t,
		map[string]string{"日期": "2026-01-02", "類型": "轉入", "金額": "77", "帳戶": "主要銀行", "轉入帳戶": "現金", "linked_id": "oo", "user_id": "other", "id": "oo"},
		map[string]string{"日期": "2026-01-02", "類型": "轉入", "金額": "77", "帳戶": "othera2", "轉入帳戶": "othera1"},
		map[string]string{"日期": "2026-01-02", "類型": "轉入", "金額": "77"},
		map[string]string{"日期": "2026-01-02", "類型": "支出", "金額": "5", "帳戶": "現金", "手續費原交易": "USD 10"},
		map[string]string{"日期": "2026-01-02", "類型": "支出", "金額": "5", "分類": "otherc2", "手續費原交易": "是"}))
	if after := strings.Join(snapshot(t, s, "other"), "\n"); after != before {
		t.Errorf("別人的資料變了\n%s\n%s", before, after)
	}
	if n := testdb.One[int](t, s, `SELECT count(*) FROM transactions t WHERE user_id = 'me' AND (linked_id IN ('oo', 'of') OR account_id LIKE 'other%' OR transfer_to_account_id LIKE 'other%' OR category_id LIKE 'other%')`); n != 0 {
		t.Errorf("%d 筆指到別人的資料", n)
	}
	if strings.Contains(text(got.Body), "秘密") {
		t.Error("回應帶出別人的內容")
	}
}
