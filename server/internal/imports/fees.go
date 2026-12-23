package imports

import (
	"strings"

	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

// 國外刷卡手續費是獨立的一筆支出，和原交易互相連結。匯出檔用「手續費原交易」欄位記下原交易的幣別與原幣金額，
// 例如「USD 100」，匯入時才接得回去。自己填「是」也可以，但同一天同帳戶有好幾筆國外消費時就分不出來。

// feeOf 整理「手續費原交易」。不是手續費時是空字串。
func feeOf(v any) string {
	text := jsin.Trim(textOr(v, ""))
	if parseBool(text) == 1 {
		return "是"
	}
	at := strings.LastIndexByte(text, ' ')
	if at < 0 {
		return ""
	}
	if amount := jsin.Number(text[at+1:]); finite(amount) && amount > 0 {
		return purchaseKey(jsin.Trim(text[:at]), amount)
	}
	return ""
}

func purchaseKey(currency string, original float64) string {
	return textx.Upper(currency) + " " + numeric(original)
}

// purchase 是可能有手續費的一筆支出。
type purchase struct {
	*half
	currency      string
	original, fee float64 // fee 是檔案裡的匯兌手續費，沒有寫是 0
}

// fees 把手續費接回同一天、同帳戶的原交易。接不上的當成一般支出。
func (l *linker) fees() error {
	var waiting []int
	for i := range l.rows {
		if l.rows[i].feeOf != "" {
			waiting = append(waiting, i)
		}
	}
	if len(waiting) == 0 {
		return nil
	}
	var list []purchase
	for i := range l.rows {
		if t := &l.rows[i]; t.kind == "expense" && t.feeOf == "" {
			list = append(list, purchase{&l.halves[i], t.currency, t.original, t.fee})
		}
	}
	if waiting = l.attach(waiting, list); len(waiting) == 0 {
		return nil
	}
	dates := make([]string, len(waiting))
	for n, i := range waiting {
		dates[n] = l.rows[i].date
	}
	old, err := l.loadPurchases(dates)
	if err != nil {
		return err
	}
	l.attach(waiting, old)
	for _, p := range old {
		if p.linkedID != "" {
			l.old = append(l.old, p.half)
		}
	}
	return nil
}

// attach 回傳還接不上的手續費。
func (l *linker) attach(waiting []int, list []purchase) (rest []int) {
	byDay, byPurchase := map[string][]purchase{}, map[string][]purchase{}
	for _, p := range list {
		day := p.date + "\n" + p.from
		byPurchase[day+"\n"+purchaseKey(p.currency, p.original)] = append(byPurchase[day+"\n"+purchaseKey(p.currency, p.original)], p)
		if textx.Upper(p.currency) != "TWD" {
			byDay[day] = append(byDay[day], p)
		}
	}
	for _, i := range waiting {
		t, h := &l.rows[i], &l.halves[i]
		day := h.date + "\n" + h.from
		var found, other []purchase
		if t.feeOf == "是" {
			found, other = pickFee(byDay[day], t.amount)
			if len(found) == 0 && len(other) == 1 { // 只有一筆國外消費，不會弄錯
				found = other
			}
		} else {
			found, other = pickFee(byPurchase[day+"\n"+t.feeOf], t.amount)
			found = append(found, other...)
		}
		if t.kind != "expense" || len(found) == 0 {
			rest = append(rest, i)
			continue
		}
		link(h, found[0].half)
		t.isFee, t.tagNames = 1, nil // 手續費不能加標籤
	}
	return rest
}

// pickFee 找出還沒有手續費的，分成匯兌手續費剛好相同的，以及沒有寫的。
func pickFee(list []purchase, fee float64) (same, unknown []purchase) {
	for _, p := range list {
		switch {
		case p.linkedID != "":
		case p.fee == fee:
			same = append(same, p)
		case p.fee == 0:
			unknown = append(unknown, p)
		}
	}
	return same, unknown
}
