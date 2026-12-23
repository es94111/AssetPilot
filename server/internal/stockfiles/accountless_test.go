package stockfiles

import (
	"testing"

	"github.com/es94111/AssetPilot/server/internal/accounts"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 帳戶刪除之後，匯出檔裡的股利沒有帳戶。匯入時照樣留白，不能擋下來。同時有配股、又分不出是哪個證券帳戶時也一樣。
func TestDividendWithoutAccountSurvives(t *testing.T) {
	s := testdb.New(t)
	h := newAPI(t, s, accounts.Register)
	seed(t, s, "from")
	seed(t, s, "to")
	testdb.Exec(t, s, `INSERT INTO accounts (id, user_id, name, category, account_type) VALUES ('to-sec2', 'to', '第二家', 'securities', '證券帳戶')`)
	for _, body := range []string{
		`{"stockId":"from-tw","date":"2026-02-02","cashDividend":1000,"accountId":"from-bank"}`,
		`{"stockId":"from-tw","date":"2026-03-02","cashDividend":500,"stockDividendShares":10,"accountId":"from-bank"}`,
	} {
		if w := h.Do("from", "POST", dividendsPath, body); w.Code != 201 {
			t.Fatal(w.Code, w.Body)
		}
	}
	if w := h.Do("from", "DELETE", "/api/accounts/from-bank", ""); w.Code != 200 { // 還有股利的帳戶不能刪除時，直接清空
		testdb.Exec(t, s, "UPDATE stock_dividends SET account_id = '' WHERE user_id = 'from'")
	}
	file := exportCSV(t, h, "from", dividendsPath)
	if got := importFile(t, h, "to", dividendsPath, file); got.Imported != 2 {
		t.Errorf("匯入得到 %+v", got)
	}
	if got := importFile(t, h, "to", dividendsPath, file); got.Imported != 0 || got.Skipped != 2 {
		t.Errorf("再匯入一次得到 %+v", got)
	}
	const saved = `SELECT string_agg(concat_ws(' ', d.date, trim_scale(d.cash_dividend), trim_scale(d.stock_dividend_shares), a.name), ', ' ORDER BY d.date)
		FROM stock_dividends d LEFT JOIN accounts a ON a.id = d.account_id AND a.user_id = d.user_id WHERE d.user_id = 'to'`
	if got := testdb.One[string](t, s, saved); got != "2026-02-02 1000 0, 2026-03-02 500 10" {
		t.Errorf("存成 %s", got)
	}
}
