package consistency

import (
	"testing"

	"github.com/es94111/AssetPilot/server/internal/accounts"
)

type account struct {
	ID, Currency, Category                             string
	Balance                                            float64
	InitialBalance                                     float64
	CycleStart, CycleEnd                               *string
	CycleSpending, LastCycleSpending, LastCyclePayment *float64
}

// 信用卡的五個數字：餘額、欠款、這一期、上一期與它的繳款。刷卡的幣別和卡片不同時，全部用同一種換算。
func TestCardNumbers(t *testing.T) {
	newHouse(t).each(func(t *testing.T, h house, b book) {
		public1 := map[string]float64{}
		for _, a := range public[struct {
			Accounts []struct {
				ID      string
				Balance float64
			}
		}](h, b, "/accounts").Accounts {
			public1[a.ID] = a.Balance
		}
		owed := map[string]float64{}
		for _, c := range get[struct {
			Cards []struct {
				ID                 string
				DebtInCardCurrency float64
			}
		}](h, b, "/api/accounts/"+b.owner+"-bank/repayment-cards").Cards {
			owed[c.ID] = c.DebtInCardCurrency
		}
		cards := map[string]account{}
		for _, a := range get[[]account](h, b, "/api/accounts") {
			same(t, a.ID+" 公開 API 的餘額", public1[a.ID], a.Balance)
			points := get[struct{ Points []struct{ Balance float64 } }](h, b, "/api/accounts/"+a.ID+"/history").Points
			same(t, a.ID+" 走勢的最後一點", points[len(points)-1].Balance, a.Balance)
			if a.Category != "credit_card" {
				continue
			}
			cards[a.ID] = a
			if debt, ok := owed[a.ID]; ok {
				same(t, a.ID+" 還款頁的欠款", debt, -a.Balance)
			}
			cycles := get[struct {
				Cycles []struct {
					Start, End        string
					Spending, Payment float64
				}
			}](h, b, "/api/accounts/"+a.ID+"/cycles?count=36").Cycles
			same(t, a.ID+" 這一期", *a.CycleSpending, cycles[0].Spending)
			same(t, a.ID+" 上一期", *a.LastCycleSpending, cycles[1].Spending)
			same(t, a.ID+" 上一期的繳款", *a.LastCyclePayment, cycles[1].Payment)
			spent, paid := 0.0, 0.0
			for _, c := range cycles {
				spent, paid = spent+c.Spending, paid+c.Payment
			}
			// 每一期刷的減掉繳的，就是期初以後增加的欠款。
			same(t, a.ID+" 各期加起來的欠款", spent-paid, a.InitialBalance-a.Balance)
			current, err := accounts.CycleSpending(t.Context(), h.s.Pool, b.owner, a.ID, a.Currency, accounts.Cycle{Start: *a.CycleStart, End: *a.CycleEnd})
			if err != nil {
				t.Fatal(err)
			}
			same(t, a.ID+" 帳單提醒看到的", current, *a.CycleSpending)
		}
		// 台幣卡：這一期刷了 100 美元（3,200）與手續費 48，上一期有 50 美元（1,600）與大賣場 1,000，已繳 2,000。
		card := cards[b.owner+"-card"]
		same(t, "台幣卡這一期", *card.CycleSpending, 3248)
		same(t, "台幣卡上一期", *card.LastCycleSpending, 2600)
		same(t, "台幣卡已繳", *card.LastCyclePayment, 2000)
		// 美元卡：1,000 日圓是 200 元、計程車 333 元，都用美元的匯率 32 換算，另外 20 美元。
		same(t, "美元卡這一期", *cards[b.owner+"-usdcard"].CycleSpending, 6.25+10.41+20)
	})
}
