// Package reconciliation 比對銀行、信用卡與券商的對帳檔和帳本，並保存對帳結果與欄位設定。
//
// 對帳只讀帳本，不新增也不修改交易。檔案解析在 imports 套件，匯入鎖與進度也和其他匯入共用同一份。
package reconciliation

import (
	"cmp"
	"math"
	"regexp"
	"slices"
	"strconv"
	"time"

	"github.com/es94111/AssetPilot/server/internal/money"
)

// 差異類型與配對信心度，對應 ReconciliationDiffKind 與 ReconciliationMatchConfidence。
const (
	KindLedgerOnly     = "ledger_only"
	KindStatementOnly  = "statement_only"
	KindAmountMismatch = "amount_mismatch"

	confidenceExact = "exact"
	confidenceFuzzy = "fuzzy"
)

// LedgerEntry 是帳本端的一筆交易。Amount 是台幣等值的正數，Direction 是 debit 或 credit。
type LedgerEntry struct {
	ID          string  `json:"id"`
	Date        string  `json:"date"`
	Amount      float64 `json:"amount"`
	Direction   string  `json:"direction"`
	Description string  `json:"description"`
	FitID       string  `json:"fitid"`
}

// StatementEntry 是對帳單端的一筆交易。Line 是來源檔的列號，同一份檔案不重複。
type StatementEntry struct {
	Line        int     `json:"line"`
	Date        string  `json:"date"`
	Amount      float64 `json:"amount"`
	Direction   string  `json:"direction"`
	Description string  `json:"description"`
	FitID       string  `json:"fitid"`
}

// Diff 對應 ReconciliationDiffItem。只有單邊時，另一邊的欄位是空字串或 0。
type Diff struct {
	Kind                 string  `json:"kind"`
	Confidence           string  `json:"confidence"`
	LedgerID             string  `json:"ledgerId"`
	StatementLine        int     `json:"statementLine"`
	Date                 string  `json:"date"`
	Direction            string  `json:"direction"`
	LedgerAmount         float64 `json:"ledgerAmount"`
	StatementAmount      float64 `json:"statementAmount"`
	Difference           float64 `json:"difference"`
	LedgerDescription    string  `json:"ledgerDescription"`
	StatementDescription string  `json:"statementDescription"`
}

type Counts struct {
	LedgerOnly     int64 `json:"ledger_only"`
	StatementOnly  int64 `json:"statement_only"`
	AmountMismatch int64 `json:"amount_mismatch"`
}

type MatchResult struct {
	Diffs          []Diff `json:"diffs"`
	MatchedCount   int    `json:"matchedCount"`
	Counts         Counts `json:"counts"`
	LedgerTotal    int    `json:"ledgerTotal"`
	StatementTotal int    `json:"statementTotal"`
}

const amountEpsilon = 0.01

func amountsEqual(a, b float64) bool { return math.Abs(a-b) < amountEpsilon }

var isoDate = regexp.MustCompile(`^(\d{4})-(\d{2})-(\d{2})$`)

// utcDays 對應 Date.UTC(年, 月, 日) 換算成的天數。不存在的日期會順延，0～99 年是 1900 年代。
// 舊交易的日期可能不是這個格式，這時是 NaN。
func utcDays(date string) float64 {
	m := isoDate.FindStringSubmatch(date)
	if m == nil {
		return math.NaN()
	}
	var n [3]int
	for i := range n {
		n[i], _ = strconv.Atoi(m[i+1])
	}
	if n[0] < 100 {
		n[0] += 1900
	}
	return float64(time.Date(n[0], time.Month(n[1]), n[2], 0, 0, 0, 0, time.UTC).Unix() / 86400)
}

type side[T any] struct {
	entry T
	day   float64
	order int  // 排序後的位置
	done  bool // 已經配對，不能再用
}

// key 是方向加上金額分組或日期。
type key struct {
	direction string
	value     float64
}

var undated = math.Inf(1) // 日期看不懂的交易在 byDay 的鍵，NaN 不能當成 map 的鍵

// amountGroup 每 0.02 元一組，相差不到 0.01 的金額一定在同一組或相鄰的組。
func amountGroup(amount float64) float64 { return math.Floor(amount * 50) }

func sides[T any](entries []T, date func(T) string, compare func(a, b T) int) []side[T] {
	out := make([]side[T], len(entries))
	for i, e := range entries {
		out[i] = side[T]{entry: e, day: utcDays(date(e))}
	}
	slices.SortStableFunc(out, func(a, b side[T]) int {
		return cmp.Or(cmp.Compare(date(a.entry), date(b.entry)), compare(a.entry, b.entry))
	})
	for i := range out {
		out[i].order = i
	}
	return out
}

// Match 對應 matchReconciliation，輸入順序不影響結果。每一筆最多配對一次，依序是：
//
//  1. 識別碼相同。金額不同時列為金額不符。
//  2. 同方向、同金額，日期相差不超過 windowDays 天。有好幾筆時取帳本中最早的，同一天取 id 最小的。
//  3. 同一天、同方向，取金額最接近的，列為金額不符。
//  4. 其餘是帳本獨有或對帳單獨有。
//
// 對帳單的日期由解析器保證有效。Node 的 amountMismatchWindowDays 沒有任何呼叫端使用，第 3 步固定為同一天。
func Match(ledgerEntries []LedgerEntry, statementEntries []StatementEntry, windowDays float64) MatchResult {
	ledger := sides(ledgerEntries, func(e LedgerEntry) string { return e.Date },
		func(a, b LedgerEntry) int { return cmp.Compare(a.ID, b.ID) })
	statement := sides(statementEntries, func(e StatementEntry) string { return e.Date },
		func(a, b StatementEntry) int { return cmp.Compare(a.Line, b.Line) })
	out := MatchResult{Diffs: []Diff{}, LedgerTotal: len(ledger), StatementTotal: len(statement)}

	byFitID := map[string][]*side[LedgerEntry]{}
	for i := range ledger {
		if id := ledger[i].entry.FitID; id != "" {
			byFitID[id] = append(byFitID[id], &ledger[i])
		}
	}
	for i := range statement {
		s := &statement[i]
		bucket := byFitID[s.entry.FitID]
		if len(bucket) == 0 {
			continue
		}
		l := bucket[0]
		byFitID[s.entry.FitID] = bucket[1:]
		l.done, s.done = true, true
		out.MatchedCount++
		if !amountsEqual(l.entry.Amount, s.entry.Amount) {
			out.add(KindAmountMismatch, confidenceExact, &l.entry, &s.entry)
		}
	}

	// 剩下的帳本交易先依金額分組，再依日期分組，兩萬筆對兩萬筆才不必逐一比較。
	byAmount := map[key][]*side[LedgerEntry]{}
	for i := range ledger {
		if l := &ledger[i]; !l.done {
			k := key{l.entry.Direction, amountGroup(l.entry.Amount)}
			byAmount[k] = append(byAmount[k], l)
		}
	}
	for i := range statement {
		s := &statement[i]
		if s.done {
			continue
		}
		var best *side[LedgerEntry]
		group := amountGroup(s.entry.Amount)
		// Large finite amounts can round group+1 back to group or overflow the
		// bucket to infinity. Keep the iteration count independent of its value.
		for delta := -1; delta <= 1; delta++ {
			neighbor := group + float64(delta)
			for _, l := range byAmount[key{s.entry.Direction, neighbor}] {
				if !l.done && amountsEqual(l.entry.Amount, s.entry.Amount) && math.Abs(l.day-s.day) <= windowDays {
					if best == nil || l.order < best.order {
						best = l
					}
					break // 組內照帳本順序，第一筆就是最早的
				}
			}
		}
		if best != nil {
			best.done, s.done = true, true
			out.MatchedCount++
		}
	}

	byDay := map[key][]*side[LedgerEntry]{}
	for i := range ledger {
		if l := &ledger[i]; !l.done {
			k := key{l.entry.Direction, l.day}
			if math.IsNaN(l.day) {
				k.value = undated
			}
			byDay[k] = append(byDay[k], l)
		}
	}
	for i := range statement {
		s := &statement[i]
		if s.done {
			continue
		}
		var best *side[LedgerEntry]
		gap := math.Inf(1)
		// 日期看不懂的帳本交易相差是 NaN，在 Node 不會被排除，所以每一天都是候選。
		for _, day := range []float64{s.day, undated} {
			for _, l := range byDay[key{s.entry.Direction, day}] {
				g := math.Abs(l.entry.Amount - s.entry.Amount)
				if !l.done && (g < gap || g == gap && best != nil && l.entry.ID < best.entry.ID) {
					best, gap = l, g
				}
			}
		}
		if best != nil {
			best.done, s.done = true, true
			out.add(KindAmountMismatch, confidenceFuzzy, &best.entry, &s.entry)
		}
	}

	for i := range ledger {
		if !ledger[i].done {
			out.add(KindLedgerOnly, confidenceExact, &ledger[i].entry, nil)
		}
	}
	for i := range statement {
		if !statement[i].done {
			out.add(KindStatementOnly, confidenceExact, nil, &statement[i].entry)
		}
	}
	return out
}

// add 對應 buildDiff，並累計各類筆數。日期與方向以帳本為準。
func (r *MatchResult) add(kind, confidence string, l *LedgerEntry, s *StatementEntry) {
	d := Diff{Kind: kind, Confidence: confidence}
	if s != nil {
		d.Date, d.Direction = s.Date, s.Direction
		d.StatementLine, d.StatementAmount, d.StatementDescription = s.Line, s.Amount, s.Description
	}
	if l != nil {
		d.Date, d.Direction = l.Date, l.Direction
		d.LedgerID, d.LedgerAmount, d.LedgerDescription = l.ID, l.Amount, l.Description
	}
	if s != nil {
		d.Difference = money.Round2(d.LedgerAmount - d.StatementAmount)
	}
	switch kind {
	case KindLedgerOnly:
		r.Counts.LedgerOnly++
	case KindStatementOnly:
		r.Counts.StatementOnly++
	default:
		r.Counts.AmountMismatch++
	}
	r.Diffs = append(r.Diffs, d)
}
