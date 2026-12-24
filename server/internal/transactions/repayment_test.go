package transactions_test

import (
	"fmt"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/accounts"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// repaid 寫入一組跨幣別還款，內容和 accounts.ExecuteRepayment 寫的相同。rate 是 NULL 時傳 nil。
func (e env) repaid(from, to string, out, in [2]float64, outCurrency, inCurrency string, outRate, inRate any) {
	e.t.Helper()
	for _, v := range []struct {
		id, kind, account, other, linked, currency string
		money                                      [2]float64 // 台幣、原幣
		rate                                       any
	}{{"o", "transfer_out", from, to, "i", outCurrency, out, outRate}, {"i", "transfer_in", to, from, "o", inCurrency, in, inRate}} {
		testdb.Exec(e.t, e.s, `INSERT INTO transactions (id, user_id, type, amount, twd_amount, original_amount, currency, fx_rate, date, account_id, transfer_to_account_id, linked_id, note, repayment_summary_id, updated_at)
			VALUES ($1, 'u', $2, $3, $3, $4, $5, $6, '2026-01-02', $7, $8, $9, '信用卡還款', 'sum', 1)`,
			v.id, v.kind, v.money[0], v.money[1], v.currency, v.rate, v.account, v.other, v.linked)
	}
}

// 從美元帳戶還台幣信用卡，只改備註時金額沒有變，信用卡那一筆與還款摘要都不能變。
//
// 還款寫入的台幣留兩位小數（3214.68），修改時算出來的台幣是整數（3215），所以要比對原幣金額、幣別與匯率有沒有改。
func TestNoteOnlyKeepsForeignRepayment(t *testing.T) {
	e := setup(t).full()
	e.repaid("usd", "card", [2]float64{3214.68, 100}, [2]float64{3214.68, 3214.68}, "USD", "TWD", "32.1468", "1")
	e.ok("PUT", path+"/o", `{"type":"transfer_out","amount":100,"currency":"USD","fxRate":32.1468,"date":"2026-01-02","accountId":"usd","note":"一月卡費"}`)
	if in, out := e.row("i")["original_amount"], e.row("o")["amount"]; in != 3214.68 || out != 3214.68 {
		t.Errorf("只改備註，信用卡收到的還款從 3214.68 變成 %v，付款的台幣變成 %v", in, out)
	}
	e.ok("PUT", path+"/o", `{"type":"transfer_out","amount":100,"currency":"USD","date":"2026-01-02","accountId":"usd","note":"沒有送匯率"}`)
	if got := e.row("i")["original_amount"]; got != 3214.68 {
		t.Errorf("沒有送匯率時變成 %v", got)
	}
	cards, _, err := accounts.EvaluateRepayment(t.Context(), e.s.Pool, "u", "2026-01-02", "usd",
		`[{"cardId":"card","cardName":"card","cardCurrency":"TWD","amount":100,"amountInCardCurrency":3214.68,"debtAtWrite":100,"transferOutId":"o","transferInId":"i"}]`)
	if err != nil || len(cards) != 1 || cards[0].Status != "intact" {
		t.Errorf("只改備註，還款摘要變成 %+v %v", cards, err)
	}
}

// 舊資料的匯率可能是 0、空白或 NULL。改台幣那一筆的金額時，用另一筆原本的台幣與原幣算出匯率（3209.92 ÷ 100.31 = 32）。
func TestPeerWithoutRate(t *testing.T) {
	for _, rate := range []any{"0", "", nil} {
		t.Run(fmt.Sprintf("匯率 %#v", rate), func(t *testing.T) {
			e := setup(t).full()
			e.repaid("bank", "usd", [2]float64{3210, 3210}, [2]float64{3209.92, 100.31}, "TWD", "USD", "1", rate)
			w := e.Do("u", "PUT", path+"/o", `{"type":"transfer_out","amount":6400,"date":"2026-01-02","accountId":"bank"}`)
			if got := e.row("i")["original_amount"]; w.Code != 200 || got != 200.0 {
				t.Errorf("得到 %d %s，付款 6400 台幣，信用卡收到 %v 美元，應為 200", w.Code, w.Body, got)
			}
		})
	}
}
