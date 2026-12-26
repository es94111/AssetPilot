package statsreport

import (
	"fmt"
	"math"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/money"
)

// 金額的寫法和網站相同，規則見 shared/design/money-cases.json 與「網站配色風格.md」。

// nt 是句子裡的台幣金額，例如 "NT$1,280"、"−NT$40"。
func nt(v float64) string {
	return minus(strings.Replace(money.FormatLedger(whole(v), "TWD"), " ", "", 1))
}

// digits 不寫幣別，例如 "1,280"、"−40"。
func digits(v float64) string { return strings.Replace(nt(v), "NT$", "", 1) }

// minus 把連字號換成和數字一樣寬的負號，和網站相同。
func minus(s string) string { return strings.Replace(s, "-", "−", 1) }

// brief 是長條上的簡寫，滿一萬寫「1.3 萬」。旁邊或其他區塊有完整的數字。
func brief(v float64) string {
	sign, size := "", math.Abs(whole(v))
	if whole(v) < 0 {
		sign = "−"
	}
	for _, unit := range []struct {
		size float64
		name string
	}{{1e8, "億"}, {1e4, "萬"}} {
		if size >= unit.size {
			places := 1
			if size >= unit.size*100 {
				places = 0
			}
			return sign + strings.TrimSuffix(fmt.Sprintf("%.*f", places, size/unit.size), ".0") + unit.name
		}
	}
	return digits(v)
}

// inCurrency 是帳戶餘額，外幣寫自己的符號與小數，例如 "US$1,100.00"。
func inCurrency(v float64, currency string) string {
	if currency == "TWD" {
		return nt(v)
	}
	unit := float64(money.SmallestUnit(currency))
	least := money.JSRound(math.Abs(v) * unit)
	if v < 0 && least > 0 {
		least = -least
	}
	return minus(money.FormatDisplay(least, currency))
}
