package smartassist

import (
	"cmp"
	"math"
	"slices"
	"strconv"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/recurring"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

const (
	maxOccurrences   = 24 // 每組只看最近幾筆
	minIntervals     = 2  // 至少三筆交易
	fullIntervals    = 3  // 四筆交易以上才有完整的信心度
	minConfidence    = 0.5
	defaultCurrency  = "TWD"
	lastSafeMonthDay = 28
)

// frequencyRules 是各週期的標準天數，以及每個間隔可以差幾天。
var frequencyRules = []struct {
	frequency       string
	days, tolerance float64
}{{"daily", 1, 1}, {"weekly", 7, 2}, {"monthly", 30, 5}, {"yearly", 365, 21}}

// entry 是參與偵測的一筆收入或支出。沒有分類或帳戶時是空字串。
type entry struct {
	id, typ    string
	amount     float64 // 台幣整數
	original   float64 // 原幣金額，沒有時是 0
	currency   string
	fxRate     string
	date       string
	categoryID string
	accountID  string
	note       string
}

// plan 是一筆現有的固定收支，金額是台幣。
type plan struct {
	typ, categoryID, accountID string
	amount                     float64
	currency, fxRate           string
}

// signature 對應 recurringSuggestionSignature。忽略清單存在資料庫，格式不能改。
func signature(typ, categoryID, accountID, currency string, amount float64) string {
	return strings.Join([]string{typ, categoryID, accountID, currency, string(store.JSNumber(amount))}, "|")
}

// groupAmount 是分組與簽章用的金額：外幣看原幣到小數兩位，匯率變動才不會拆散同一筆帳單。
func groupAmount(currency string, amount, original float64) float64 {
	if currency != defaultCurrency && original > 0 {
		return money.Round2(original)
	}
	return money.JSRound(amount)
}

func currencyCode(code string) string { return textx.Upper(cmp.Or(code, defaultCurrency)) }

func (e entry) group() string {
	currency := currencyCode(e.currency)
	return signature(e.typ, e.categoryID, e.accountID, currency, groupAmount(currency, e.amount, e.original))
}

// matchFrequency 對應同名函式。沒有符合的週期時 frequency 是空字串。
func matchFrequency(intervals []float64) (frequency string, confidence float64) {
	if len(intervals) < minIntervals {
		return "", 0
	}
	middle := median(intervals)
	if middle <= 0 {
		return "", 0
	}
	for _, rule := range frequencyRules {
		deviation := math.Abs(middle - rule.days)
		if deviation > rule.tolerance {
			continue
		}
		fit := 0.0
		for _, days := range intervals {
			fit += 1 - min(1, math.Abs(days-rule.days)/rule.tolerance)
		}
		fit /= float64(len(intervals))
		// 乘以 0.5 不會有捨入，arm64 合併運算也不影響結果。
		regularity := 0.5*(1-deviation/rule.tolerance) + 0.5*fit
		c := regularity * min(1, float64(len(intervals))/fullIntervals)
		if frequency == "" || c > confidence {
			frequency, confidence = rule.frequency, c
		}
	}
	return frequency, confidence
}

func median(values []float64) float64 {
	sorted := slices.Sorted(slices.Values(values))
	middle := len(sorted) / 2
	if len(sorted)%2 == 1 {
		return sorted[middle]
	}
	return (sorted[middle-1] + sorted[middle]) / 2
}

// detect 對應 detectRecurringPatterns，回傳所有符合的組合。today 之後的交易不列入。
func detect(entries []entry, today string) []RecurringSuggestion {
	groups := map[string][]entry{}
	var order []string // 排序條件都相同時，以第一次出現的先後為準
	for _, e := range entries {
		age, ok := daysBetween(e.date, today)
		if (e.typ != "income" && e.typ != "expense") || money.JSRound(e.amount) <= 0 || !ok || age < 0 {
			continue
		}
		key := e.group()
		if groups[key] == nil {
			order = append(order, key)
		}
		groups[key] = append(groups[key], e)
	}
	var out []RecurringSuggestion
	for _, key := range order {
		if s, ok := pattern(groups[key], today); ok {
			out = append(out, s)
		}
	}
	slices.SortStableFunc(out, func(a, b RecurringSuggestion) int {
		return cmp.Or(
			cmp.Compare(b.Confidence, a.Confidence),
			cmp.Compare(b.Occurrences, a.Occurrences),
			cmp.Compare(b.Amount, a.Amount),
			// ID 只有小寫英數字，直接比較就和 localeCompare 相同。
			cmp.Compare(deref(a.CategoryID), deref(b.CategoryID)),
		)
	})
	return out
}

// pattern 判斷同一組交易是不是還在持續的固定收支。
func pattern(group []entry, today string) (RecurringSuggestion, bool) {
	slices.SortStableFunc(group, func(a, b entry) int { return cmp.Compare(a.date, b.date) })
	group = group[max(0, len(group)-maxOccurrences):]
	var intervals []float64
	for i := 1; i < len(group); i++ {
		days, _ := daysBetween(group[i-1].date, group[i].date) // detect 已經排除無效日期
		intervals = append(intervals, float64(days))
	}
	frequency, confidence := matchFrequency(intervals)
	if frequency == "" || confidence < minConfidence {
		return RecurringSuggestion{}, false
	}
	// 排程以起始日的日子為準，而建議的起始日是下一次的日期。29 日以後遇到小月會提前，
	// 之後就回不來（8/31、9/30、10/30），所以不建議這種每月固定收支。
	if frequency == "monthly" && slices.ContainsFunc(group, monthEnd) {
		return RecurringSuggestion{}, false
	}
	latest := group[len(group)-1]
	// 下一次的日期已經過了就不建議，否則使用者一儲存就會補登過去的交易。
	// Node 另外檢查太久沒有出現的組合，條件比這裡寬，不會多排除任何一組。
	next := recurring.NextDate(latest.date, frequency, "")
	if next == "" || next < today {
		return RecurringSuggestion{}, false
	}
	s := RecurringSuggestion{
		CategoryID: optional(latest.categoryID), AccountID: optional(latest.accountID),
		Type: latest.typ, Amount: money.JSRound(latest.amount), SuggestedAmount: money.JSRound(latest.amount),
		Currency: currencyCode(latest.currency), FxRate: cmp.Or(latest.fxRate, "1"),
		Frequency: frequency, Confidence: money.Round2(confidence), Occurrences: len(group),
		FirstDate: group[0].date, LastDate: latest.date, SampleNote: latest.note,
		LatestTransactionID: latest.id, SuggestedStartDate: next,
	}
	if latest.original > 0 {
		s.SuggestedAmount = money.Round2(latest.original)
	}
	for _, e := range group {
		s.TransactionIDs = append(s.TransactionIDs, e.id)
	}
	s.Signature = signature(s.Type, latest.categoryID, latest.accountID, s.Currency, groupAmount(s.Currency, s.Amount, s.SuggestedAmount))
	return s, true
}

func monthEnd(e entry) bool {
	day, _ := strconv.Atoi(e.date[len("2026-01-"):])
	return day > lastSafeMonthDay
}

// withoutPlans 對應 filterExistingRecurring，拿掉已經設成固定收支的組合。
func withoutPlans(suggestions []RecurringSuggestion, plans []plan) []RecurringSuggestion {
	return slices.DeleteFunc(suggestions, func(s RecurringSuggestion) bool {
		amount := groupAmount(s.Currency, s.Amount, s.SuggestedAmount)
		return slices.ContainsFunc(plans, func(p plan) bool {
			currency := currencyCode(p.currency)
			if p.typ != s.Type || p.categoryID != deref(s.CategoryID) || p.accountID != deref(s.AccountID) || currency != s.Currency {
				return false
			}
			if currency == defaultCurrency {
				return money.JSRound(p.amount) == amount
			}
			rate := jsin.Number(p.fxRate)
			if rate == 0 || math.IsNaN(rate) {
				rate = 1
			}
			// 固定收支只存台幣整數，換回原幣最多差半元台幣，再加上原幣的一分。
			return math.Abs(money.Round2(p.amount/rate)-amount) <= 0.5/rate+0.01
		})
	})
}

func optional(s string) *string {
	if s == "" {
		return nil
	}
	return &s
}
