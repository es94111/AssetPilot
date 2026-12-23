package imports

import (
	"math"
	"strings"

	"github.com/cockroachdb/apd/v3"

	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/tags"
	"github.com/es94111/AssetPilot/server/internal/textx"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

type transactionRow struct {
	idx                              int
	id, kind, date                   string
	categoryID, accountID, toAccount string
	accountName, toAccountName       string // 檔案裡的帳戶名稱
	otherCategoryID                  string // 另一種收支類型的同名分類，只用來判斷重複
	note, currency, fxRate, tags     string
	amount, original, twd, fee       float64
	written                          float64 // 檔案裡的金額，還沒換算成台幣
	tagNames                         []string
	linkedID                         string
	excluded                         int64
	currencyWritten                  bool   // 檔案有寫幣別
	isFee                            bool   // 有「手續費原交易」。接不上原交易時改回 false
	purchase                         string // 原交易的幣別與原幣金額，只寫「是」時是空字串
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

// parseTransactions 檢查每一列，回傳可以匯入的，包含帳本裡已經有的。
func parseTransactions(rows []any, ids lookup, bad *rejected) ([]transactionRow, error) {
	out := make([]transactionRow, 0, len(rows))
	for i, row := range rows {
		if row == nil {
			return nil, nullRowError{"date"}
		}
		t, reason := parseTransaction(row, ids)
		if reason != "" {
			bad.add(i, reason)
			continue
		}
		t.idx = i
		out = append(out, t)
	}
	return out, nil
}

// parseTransaction 回傳的 reason 不是空白時，這一列不匯入。檢查順序和 Node 相同，只回報第一個問題。
func parseTransaction(row any, ids lookup) (t transactionRow, reason string) {
	rawDate, rawKind := cell(row, "date", "日期"), cell(row, "type", "類型")
	twdCell := cell(row, "twdAmount", "twd_amount", "台幣金額")
	var n numbers
	t.amount = n.read(cell(row, "amount", "金額"))
	t.original = n.or(cell(row, "originalAmount", "original_amount", "原始金額"), t.amount)
	t.twd = n.or(twdCell, 0)
	t.fee = n.or(cell(row, "fxFee", "fx_fee", "匯兌手續費"), 0)
	t.fxRate = textOr(cell(row, "fxRate", "fx_rate", "匯率"), "1")
	rate := n.read(t.fxRate)
	if strings.Contains(t.fxRate, ",") {
		t.fxRate = numeric(rate) // 存成一般數字，其他地方才讀得懂
	}
	t.currency = jsin.Trim(textOr(cell(row, "currency", "幣別"), ""))
	if t.currencyWritten = t.currency != ""; !t.currencyWritten {
		t.currency = "TWD"
	}

	t.date = usertime.NormalizeDate(textOr(rawDate, ""))
	kind, known := transactionKind(rawKind)
	switch {
	case t.date == "":
		return t, "日期不存在，或格式不是 YYYY-MM-DD"
	case n.problem != "":
		return t, n.problem
	case !finite(t.amount) || t.amount <= 0:
		return t, "金額無效"
	case !finite(t.original) || t.original < 0 || !finite(t.twd) || t.twd < 0 || !finite(t.fee) || t.fee < 0:
		return t, "原始金額、台幣金額與手續費必須為有限且不可為負的數值"
	case t.twd != 0 && math.Abs(t.twd-t.amount) > 0.001: // 台幣金額 0 是舊版自己匯出的 Excel 留下的，和畫面一樣當成沒有填
		return t, "台幣金額必須與交易金額一致"
	case !finite(rate) || rate <= 0:
		return t, "匯率必須為有限且大於 0 的數值"
	case !known:
		return t, "未知類型「" + jsin.Text(rawKind) + "」"
	}
	// 0 只會出現在自己的匯出檔，金額原樣還原。留白才可能是使用者只填了原幣金額。
	if t.written = t.amount; twdCell == "" {
		if t.amount = twdAmount(t.amount, t.original, t.currency, rate); !(t.amount > 0) {
			return t, "金額無效"
		}
	}
	if t.twd == 0 {
		t.twd = t.amount
	}
	t.kind = kind
	if !t.transfer() {
		t.categoryID, t.otherCategoryID = ids.category(kind, jsin.Trim(jsin.Text(cell(row, "category", "分類"))))
		if t.categoryID == "" {
			t.categoryID, t.otherCategoryID = t.otherCategoryID, ""
		}
	}
	t.accountName = jsin.Trim(jsin.Text(cell(row, "account", "帳戶")))
	t.toAccountName = jsin.Trim(jsin.Text(cell(row, "transferToAccount", "transfer_to_account", "轉入帳戶")))
	t.accountID, t.toAccount = ids.accounts[t.accountName], ids.accounts[t.toAccountName]
	t.note = textOr(cell(row, "note", "備註"), "")
	t.purchase, t.isFee = feeOf(cell(row, "feeOf", "fee_of", "手續費原交易"))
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
