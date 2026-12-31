package dashboard

import (
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
	"github.com/es94111/AssetPilot/server/internal/usersettings"
)

// 首頁一次只放一張引導卡。新手一步一步做完四件事，之後很久沒記帳才再出現。
func TestHomeStart(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	testdb.User(t, s, "u")
	h := homeCase{t, s}
	testdb.Exec(t, s, `INSERT INTO accounts (id, user_id, name, category, account_type, initial_balance, currency, is_active) VALUES ('cash', 'u', '現金', 'cash', '現金', 0, 'TWD', 1)`)
	now, query := "2026-12-31 04:00:00", ""
	card := func(what, want string) {
		t.Helper()
		same(t, what, h.get(now, query).Start, want)
	}
	put := func(body string) {
		t.Helper()
		if w := testapi.New(t, s, usersettings.Register).Do("u", "PUT", "/api/user/settings/start", body); w.Code != 200 {
			t.Fatalf("%d %s", w.Code, w.Body)
		}
	}
	card("用了很久才第一次記帳，也教他記第一筆", `{"card":"start"}`)
	testdb.Exec(t, s, `UPDATE users SET created_at = '2026-12-02'`)
	card("新帳號", `{"card":"start"}`)
	query = "?yearMonth=2026-11"
	card("過去的月份", `null`)
	query = ""

	h.add("2026-11-20 expense 120 - cash") // 搬來的人匯入的都是以前的帳
	card("記了第一筆", `{"card":"list","name":"list","steps":{"budget":false,"balance":false,"recurring":false}}`)
	h.budget("2026-11", 9000)
	card("上個月的預算不算", `{"card":"list","name":"list","steps":{"budget":false,"balance":false,"recurring":false}}`)
	h.budget("2026-12", 20000)
	testdb.Exec(t, s, `UPDATE accounts SET initial_balance = 5000`)
	card("設好預算和餘額", `{"card":"list","name":"list","steps":{"budget":true,"balance":true,"recurring":false}}`)
	testdb.Exec(t, s, `UPDATE accounts SET initial_balance = 0`)
	put(`{"name":"balance","putAway":true}`)
	card("填的金額剛好等於記過的收支，期初餘額是 0", `{"card":"list","name":"list","steps":{"budget":true,"balance":true,"recurring":false}}`)
	put(`{"name":"balance","putAway":false}`)
	card("沒有填過", `{"card":"list","name":"list","steps":{"budget":true,"balance":false,"recurring":false}}`)
	testdb.Exec(t, s, `INSERT INTO accounts (id, user_id, name, category, account_type, initial_balance, currency, is_active) VALUES ('bank', 'u', '薪轉戶', 'bank', '銀行', 0, 'TWD', 1)`)
	card("另外加了帳戶，代表看過帳戶了", `{"card":"list","name":"list","steps":{"budget":true,"balance":true,"recurring":false}}`)
	put(`{"name":"list","putAway":true}`)
	card("收起來", `null`)
	put(`{"name":"list","putAway":false}`)
	h.recur("房租", "expense", 600, "monthly", "2027-01-05", "bank")
	card("都做完了", `{"card":"done","name":"list","steps":{"budget":true,"balance":true,"recurring":true}}`)

	testdb.Exec(t, s, `UPDATE users SET created_at = '2026-12-01T00:00:00.000Z'`)
	card("帳號滿 30 天，最近一筆是 41 天前", `{"card":"back","name":"back:personal:2026-11-20","lastDate":"2026-11-20"}`)
	put(`{"name":"back:personal:2026-11-20","putAway":true}`)
	card("同一段空白收過就不再出現", `null`)
	h.add("2026-12-01 expense 5 - cash", "2027-01-01 expense 5 - cash") // 先記好的未來支出不算最近記過
	card("又隔了 30 天", `{"card":"back","name":"back:personal:2026-12-01","lastDate":"2026-12-01"}`)
	testdb.Exec(t, s, `UPDATE users SET created_at = '2026-01-01'`)
	now = "2026-12-30 04:00:00"
	card("29 天不算很久", `null`)
	now = "2026-12-31 04:00:00"
	testdb.Exec(t, s, `INSERT INTO stocks (id, user_id, symbol, name) VALUES ('s', 'u', '0050', '元大台灣50')`)
	testdb.Exec(t, s, `INSERT INTO stock_transactions (id, user_id, stock_id, type, date, shares, price) VALUES ('buy', 'u', 's', 'buy', '2026-12-28', 1, 100)`)
	card("沒有記收支，但前幾天買過股票", `null`)
}

// 共用帳本：不放個人的起步清單；很久沒記時，能記帳的人才看得到；沒有紀錄時由畫面自己說明。
func TestHomeStartInSharedLedger(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	for _, u := range []string{"data", "owner", "editor", "viewer"} {
		testdb.User(t, s, u)
	}
	testdb.Exec(t, s, `INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, timezone, is_shared, created_at) VALUES ('L', '家用', 'owner', 'data', 'Asia/Taipei', 1, 1)`)
	testdb.Exec(t, s, `INSERT INTO ledger_members (ledger_id, user_id, role) VALUES ('L', 'owner', 'owner'), ('L', 'editor', 'editor'), ('L', 'viewer', 'viewer')`)
	a := testapi.NewAt(t, s, time.Date(2026, 12, 31, 4, 0, 0, 0, time.UTC), Register, usersettings.Register)
	card := func(what, user, want string) {
		t.Helper()
		var home homePayload
		decode(t, a.Do(user, "GET", "/api/home", "", "X-Ledger-Id", "L"), &home)
		same(t, what, home.Start, want)
	}
	card("還沒有人記帳", "owner", `null`)
	testdb.Exec(t, s, `INSERT INTO transactions (id, user_id, type, amount, date) VALUES ('d', 'data', 'expense', 31, '2026-08-20')`)
	const back = `{"card":"back","name":"back:L:2026-08-20","lastDate":"2026-08-20"}`
	card("很久沒記", "owner", back)
	card("可以記帳的人", "editor", back)
	card("只能看的人", "viewer", `null`)
	testdb.Exec(t, s, `UPDATE users SET created_at = '2026-12-30' WHERE id = 'editor'`)
	card("剛加入的新帳號，不說好久不見，也不放個人的清單", "editor", `null`)
	if w := a.Do("owner", "PUT", "/api/user/settings/start", `{"name":"back:L:2026-08-20","putAway":true}`); w.Code != 200 {
		t.Fatalf("%d %s", w.Code, w.Body)
	}
	card("收起來以後", "owner", `null`)
	testdb.Exec(t, s, `UPDATE users SET created_at = '2026-01-01' WHERE id = 'editor'`)
	card("別人收起來，不影響自己", "editor", back)
}
