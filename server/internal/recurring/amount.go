package recurring

import (
	"fmt"
	"math"

	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/rates"
)

// 固定收支只存一個金額與匯率，資料表沒有原幣金額的欄位。金額是台幣，台幣的固定收支存整數；
// 外幣的存「原幣 × 匯率」不取整的結果，才換得回使用者填的 9.99。v6 存的是台幣整數，
// 9.99 美元 × 31 存成 310，換回來就變成 10。以前存的整數照舊讀取，算出來和以前相同。

// stored 是要存進 recurring.amount 的金額。
func stored(c rates.Conversion) (float64, error) {
	if c.Currency == "TWD" {
		return money.JSRound(c.TWD), nil
	}
	exact, err := money.Product(money.Round2(c.OriginalAmount), c.FxRate)
	if err != nil {
		return 0, fmt.Errorf("換算固定收支的金額: %w", err)
	}
	return exact, nil
}

// InTWD 把 recurring.amount 換成入帳的台幣金額。外幣取整數，和一般的外幣交易相同。
func InTWD(amount float64, currency *string) float64 {
	if money.NormalizeCurrency(deref(currency)) == "TWD" {
		return amount
	}
	return money.JSRound(amount)
}

// originalAmount 把 recurring.amount 換回原幣，四捨五入到小數第 2 位。
//
// 從舊版升級的資料庫沒有限制金額，這裡要自己擋下交易不能存的值。
func originalAmount(twd float64, currency, rate string) (float64, error) {
	original := twd
	if currency != "TWD" {
		var err error
		if original, err = money.FromTWD(twd, rate); err != nil {
			return 0, err
		}
	}
	for _, v := range []float64{twd, original} {
		if !(v >= 0) || math.IsInf(v, 0) {
			return 0, fmt.Errorf("金額 %v（%s，匯率 %s）不能入帳", twd, currency, rate)
		}
	}
	return original, nil
}
