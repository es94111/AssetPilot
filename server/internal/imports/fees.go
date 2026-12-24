package imports

import (
	"strings"

	"github.com/es94111/AssetPilot/server/internal/jsin"
)

// 國外刷卡手續費是獨立的一筆支出，和原交易互相連結。匯出檔用「手續費原交易」欄位記下原交易的幣別與原幣金額，
// 例如「USD 100」，匯入時才接得回去。自己填「是」也可以，但同一天同帳戶有好幾筆國外消費時就分不出來。

// feeOf 整理「手續費原交易」。不是手續費時 isFee 是 false，只寫「是」時 purchase 是空字串。
func feeOf(v any) (purchase string, isFee bool) {
	text := jsin.Trim(textOr(v, ""))
	if parseBool(text) == 1 {
		return "", true
	}
	at := strings.LastIndexByte(text, ' ')
	if at < 0 {
		return "", false
	}
	if amount, ok := parseNumber(text[at+1:]); ok && finite(amount) && amount > 0 {
		return purchaseKey(currencyOf(text[:at]), amount), true
	}
	return "", false
}

func purchaseKey(currency string, original float64) string { return currency + " " + numeric(original) }

// feeKey 是手續費與原交易共同的條件。category 是 anything 時不看分類，purchase 是空字串時不看是哪一筆消費。
type feeKey struct {
	date, account, purchase, category string
	fee                               float64
}

// attachFees 把手續費接到同一天、同帳戶的消費，回傳接不上的。
//
// sameCategory 是 true 時只接分類相同的。檔案有寫匯兌手續費的，金額要相符。
func attachFees(fees, purchases []*half, sameCategory bool) (rest []*half) {
	if len(fees) == 0 || len(purchases) == 0 {
		return fees
	}
	byKey := map[feeKey][]*half{}
	left := map[feeKey]int{} // 還沒有手續費的消費有幾筆，只寫「是」的手續費要剛好一筆才接
	keys := func(p *half) (out []feeKey) {
		names := []string{purchaseKey(p.currency, p.original), ""}
		if !p.foreign() {
			names = names[:1]
		}
		for _, name := range names {
			k := feeKey{p.date, p.from, name, p.category, p.fee}
			if !sameCategory {
				k.category = anything
			}
			out = append(out, k)
		}
		return out
	}
	for _, p := range purchases {
		if p.linkedID != "" {
			continue
		}
		for _, k := range keys(p) {
			byKey[k] = append(byKey[k], p)
			left[k]++
		}
	}
	take := func(f *half, fee float64) bool {
		k := feeKey{f.date, f.from, f.detail, f.category, fee}
		if !sameCategory {
			k.category = anything
		}
		if fee == 0 && f.anyPurchase && left[k] != 1 {
			return false
		}
		list := byKey[k]
		for len(list) > 0 && list[0].linkedID != "" {
			list = list[1:]
		}
		if len(list) == 0 {
			return false
		}
		link(f, list[0])
		for _, k := range keys(list[0]) {
			left[k]--
		}
		byKey[k] = list[1:]
		return true
	}
	rest = fees
	for _, sameFee := range []bool{true, false} {
		var next []*half
		for _, f := range rest {
			fee := 0.0
			if sameFee {
				fee = f.amount
			}
			if f.kind != "expense" || !take(f, fee) {
				next = append(next, f)
			}
		}
		rest = next
	}
	return rest
}
