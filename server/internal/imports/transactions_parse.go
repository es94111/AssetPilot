package imports

import (
	"math"
	"strings"

	"github.com/cockroachdb/apd/v3"

	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/tags"
	"github.com/es94111/AssetPilot/server/internal/textx"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// lookup 用檔案裡的名稱找出分類與帳戶的 ID。
type lookup struct{ categories, accounts map[string]string }

// newLookup 對應 catMap 與 accMap。子分類另外以「上層 > 名稱」查找；
// 只寫名稱時取第一個同名分類，不看收支類型。同名帳戶取最後一個。
func newLookup(categories []dbq.ImportsCategoriesRow, accounts []dbq.ImportsAccountsRow) lookup {
	l := lookup{map[string]string{}, map[string]string{}}
	names := make(map[string]string, len(categories))
	for _, c := range categories {
		names[c.ID] = c.Name
	}
	for _, c := range categories {
		if parent, ok := names[c.ParentID]; ok {
			l.categories[parent+" > "+c.Name] = c.ID
		}
		if l.categories[c.Name] == "" {
			l.categories[c.Name] = c.ID
		}
	}
	for _, a := range accounts {
		l.accounts[a.Name] = a.ID
	}
	return l
}

type transactionRow struct {
	idx                              int
	id, kind, date                   string
	categoryID, accountID, toAccount string
	note, currency, fxRate, tags     string
	amount, original, twd, fee       float64
	written                          float64 // 檔案裡的金額，還沒換算成台幣
	tagNames                         []string
	linkedID                         string
	excluded                         int64
}

func (t transactionRow) transfer() bool { return t.kind == "transfer_out" || t.kind == "transfer_in" }

func transactionKind(v any) (string, bool) {
	switch v {
	case "收入":
		return "income", true
	case "支出":
		return "expense", true
	case "轉出":
		return "transfer_out", true
	case "轉入":
		return "transfer_in", true
	}
	return "", false
}

// parseTransactions 檢查每一列。existing 是帳本裡已有交易的雜湊，重複的列直接略過，不算錯誤。
func parseTransactions(rows []any, ids lookup, existing map[string]bool, bad *rejected) ([]transactionRow, error) {
	var out []transactionRow
	seen := map[string]bool{} // 檔案裡已經出現過的
	for i, row := range rows {
		if row == nil {
			return nil, nullRowError{"date"}
		}
		t, reason := parseTransaction(row, ids)
		if reason != "" {
			bad.add(i, reason)
			continue
		}
		hash := audit.TxHash(t.date, t.kind, t.categoryID, t.amount, t.accountID, t.note)
		// 修正前匯入的外幣交易，amount 存的是檔案裡的原幣金額，也要認得。
		old := audit.TxHash(t.date, t.kind, t.categoryID, t.written, t.accountID, t.note)
		if existing[hash] || existing[old] || seen[hash] {
			bad.skipped++
			continue
		}
		seen[hash] = true
		t.idx = i
		out = append(out, t)
	}
	return out, nil
}

// parseTransaction 回傳的 reason 不是空白時，這一列不匯入。檢查順序和 Node 相同，只回報第一個問題。
func parseTransaction(row any, ids lookup) (t transactionRow, reason string) {
	rawDate, rawKind := cell(row, "date", "日期"), cell(row, "type", "類型")
	twdCell := cell(row, "twdAmount", "twd_amount", "台幣金額")
	t.amount = number(cell(row, "amount", "金額"))
	t.original = numberOr(cell(row, "originalAmount", "original_amount", "原始金額"), t.amount)
	t.twd = numberOr(twdCell, 0)
	t.fee = numberOr(cell(row, "fxFee", "fx_fee", "匯兌手續費"), 0)
	t.fxRate = textOr(cell(row, "fxRate", "fx_rate", "匯率"), "1")
	if t.currency = jsin.Trim(textOr(cell(row, "currency", "幣別"), "TWD")); t.currency == "" {
		t.currency = "TWD"
	}

	// 已經是 YYYY-MM-DD 的文字原樣使用，2 月 31 日也會通過，和 Node 相同。
	if s, ok := rawDate.(string); ok && audit.IsValidISO8601Date(s) {
		t.date = s
	} else {
		t.date = usertime.NormalizeDate(textOr(rawDate, ""))
	}
	kind, known := transactionKind(rawKind)
	rate := jsin.Number(t.fxRate)
	switch {
	case !audit.IsValidISO8601Date(t.date):
		return t, "日期格式必須為 YYYY-MM-DD"
	case !finite(t.amount) || t.amount <= 0:
		return t, "金額無效"
	case !finite(t.original) || t.original < 0 || !finite(t.twd) || t.twd < 0 || !finite(t.fee) || t.fee < 0:
		return t, "原始金額、台幣金額與手續費必須為有限且不可為負的數值"
	case twdCell != "" && math.Abs(t.twd-t.amount) > 0.001:
		return t, "台幣金額必須與交易金額一致"
	case !finite(rate) || rate <= 0:
		return t, "匯率必須為有限且大於 0 的數值"
	case !known:
		return t, "未知類型「" + jsin.Text(rawKind) + "」"
	}
	if t.written = t.amount; twdCell == "" {
		t.amount = twdAmount(t.amount, t.original, t.currency, rate)
		t.twd = t.amount
		if !(t.amount > 0) {
			return t, "金額無效"
		}
	}
	t.kind = kind
	if !t.transfer() {
		t.categoryID = ids.categories[jsin.Text(cell(row, "category", "分類"))]
	}
	t.accountID = ids.accounts[jsin.Text(cell(row, "account", "帳戶"))]
	t.toAccount = ids.accounts[jsin.Text(cell(row, "transferToAccount", "transfer_to_account", "轉入帳戶"))]
	t.note = textOr(cell(row, "note", "備註"), "")
	t.tags = textOr(cell(row, "tags", "標籤"), "[]")
	t.excluded = parseBool(cell(row, "excludeFromStats", "exclude_from_stats", "排除統計"))
	if tags.Taggable(t.kind) {
		t.tagNames = tags.ParseCell(t.tags)
	}
	return t, ""
}

// twdAmount 對應 lib/transactionImportAmount.ts 的 importedTwdAmount：檔案沒有填台幣金額時，算出這筆交易的台幣金額。
//
// 交易的 amount 與 twd_amount 都是台幣，原幣金額另外存在 original_amount。所以檔案的「金額」通常已經是台幣。
// 例外是外幣交易只寫了原幣金額（沒有原始金額，或原始金額和金額相同），這時要乘上匯率。
// 匯率是 1（包括沒有填）時無法換算，照原金額。
func twdAmount(amount, original float64, currency string, rate float64) float64 {
	if textx.Upper(currency) == "TWD" || original != amount || rate == 1 {
		return amount
	}
	var x, r apd.Decimal
	if _, err := x.SetFloat64(amount); err != nil {
		return 0
	}
	if _, err := r.SetFloat64(rate); err != nil {
		return 0
	}
	twd, err := money.ToTWD(&x, &r, new(apd.Decimal))
	if err != nil {
		return 0
	}
	out, _ := twd.Float64()
	return out
}

type importWarning struct {
	Row    int    `json:"row"`
	Type   string `json:"type"`
	Reason string `json:"reason"`
}

// pairTransfers 把同一天、同金額的轉出與轉入依出現順序互相連結，配不到的列出警告。
func pairTransfers(rows []transactionRow) []importWarning {
	type key struct {
		date   string
		amount float64
	}
	type group struct{ outs, ins []*transactionRow }
	groups := map[key]*group{}
	var order []*group
	for i := range rows {
		t := &rows[i]
		if !t.transfer() {
			continue
		}
		k := key{t.date, t.amount}
		if groups[k] == nil {
			groups[k] = &group{}
			order = append(order, groups[k])
		}
		if t.kind == "transfer_out" {
			groups[k].outs = append(groups[k].outs, t)
		} else {
			groups[k].ins = append(groups[k].ins, t)
		}
	}
	var warnings []importWarning
	unpaired := func(rest []*transactionRow, reason string) {
		for _, t := range rest {
			warnings = append(warnings, importWarning{t.idx + 2, "unpaired_transfer", reason})
		}
	}
	for _, g := range order {
		pairs := min(len(g.outs), len(g.ins))
		for i := range pairs {
			g.outs[i].linkedID, g.ins[i].linkedID = g.ins[i].id, g.outs[i].id
		}
		unpaired(g.outs[pairs:], "未找到對應轉入")
		unpaired(g.ins[pairs:], "未找到對應轉出")
	}
	return warnings
}

// knownColumns 之外的欄位會列在回應的 unknownColumns。中文欄位名稱也算，這是 Node 現在的行為。
const knownColumns = " date type category amount account note "

func unknownColumns(columns []string) []string {
	out := []string{}
	for _, c := range columns {
		if strings.ContainsRune(c, ' ') || !strings.Contains(knownColumns, " "+c+" ") {
			out = append(out, c)
		}
	}
	return out
}
