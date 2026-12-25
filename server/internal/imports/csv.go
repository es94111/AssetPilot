// Package imports 解析對帳資料。是否整批寫入由呼叫端決定。
package imports

import (
	"bytes"
	"cmp"
	"encoding/json/jsontext"
	"encoding/json/v2"
	"errors"
	"fmt"
	"math"
	"slices"
	"strconv"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

const MaxCSVRows = 20000

type CSVProfile struct {
	Delimiter  string `json:"delimiter"`
	HasHeader  *bool  `json:"hasHeader"`
	SkipRows   int    `json:"skipRows"`
	DateFormat string `json:"dateFormat"`
	AmountSign string `json:"amountSign"`
	// 缺欄訊息列出設定中的原始順序，不能依 Go map 的迭代順序排列。
	Columns jsontext.Value `json:"columns"`
}

type CSVRow struct {
	Line        int     `json:"line"`
	FitID       string  `json:"fitid"`
	Date        string  `json:"date"`
	Amount      float64 `json:"amount"`
	Direction   string  `json:"direction"`
	Description string  `json:"description"`
	Account     string  `json:"account"`
}

type CSVRowError struct {
	Line   int    `json:"line"`
	Reason string `json:"reason"`
}

type CSVResult struct {
	Profile        CSVProfile    `json:"profile"`
	Headers        []string      `json:"headers"`
	Rows           []CSVRow      `json:"rows"`
	Errors         []CSVRowError `json:"errors"`
	MissingColumns []string      `json:"missingColumns"`
}

func csvColumns(raw jsontext.Value) (map[string]string, []string, error) {
	if raw.Kind() != '{' {
		return nil, nil, errors.New("缺少欄位對應設定（columns）")
	}
	dec := jsontext.NewDecoder(bytes.NewReader(raw))
	if _, err := dec.ReadToken(); err != nil {
		return nil, nil, err
	}
	columns := make(map[string]string)
	var referenced []string
	for dec.PeekKind() != '}' {
		key, err := dec.ReadToken()
		if err != nil {
			return nil, nil, err
		}
		// ReadToken 的內容只在下一次讀取前有效。
		field := key.String()
		var name string
		if err := json.UnmarshalDecode(dec, &name); err != nil {
			return nil, nil, err
		}
		if name != "" {
			columns[field] = name
			referenced = append(referenced, name)
		}
	}
	if columns["date"] == "" {
		return nil, nil, errors.New("欄位對應缺少日期欄（columns.date）")
	}
	split := columns["debit"] != "" || columns["credit"] != ""
	if columns["amount"] != "" && split {
		return nil, nil, errors.New("金額欄只能二選一：amount，或 debit／credit 分欄")
	}
	if columns["amount"] == "" && !split {
		return nil, nil, errors.New("欄位對應缺少金額欄（columns.amount 或 columns.debit／credit）")
	}
	return columns, referenced, nil
}

// ParseReconciliationCSV 接收已完成字元解碼的對帳內容。檔案錯誤回傳 error，
// 個別列錯誤放入 Errors，並保留同一檔案中其他可解析的列。
func ParseReconciliationCSV(text string, profile CSVProfile) (CSVResult, error) {
	columns, referenced, err := csvColumns(profile.Columns)
	if err != nil {
		return CSVResult{}, err
	}
	profile.Delimiter = cmp.Or(profile.Delimiter, ",")
	if profile.HasHeader == nil {
		profile.HasHeader = new(true)
	}
	profile.SkipRows = max(0, profile.SkipRows)
	profile.DateFormat = cmp.Or(profile.DateFormat, "auto")
	profile.AmountSign = cmp.Or(profile.AmountSign, "signed")
	rows, broken := parseDelimited(text, profile.Delimiter)
	if len(rows) == 0 {
		return CSVResult{}, errors.New("CSV 檔案為空")
	}
	if profile.SkipRows >= len(rows) {
		return CSVResult{}, errors.New("略過前導列後已無資料")
	}
	rows = rows[profile.SkipRows:]
	out := CSVResult{Profile: profile}
	line := profile.SkipRows + 1
	first := line
	if *profile.HasHeader {
		first++
	}
	if len(broken) > 0 && broken[0] < first {
		return CSVResult{}, fmt.Errorf("第 %d 列%s", broken[0], openQuote)
	}
	if *profile.HasHeader {
		out.Headers, rows = rows[0], rows[1:]
		line++
	}
	column := func(name string) int { return slices.Index(out.Headers, name) }
	if !*profile.HasHeader {
		column = nthColumn
	}
	for _, name := range referenced {
		if column(name) < 0 {
			out.MissingColumns = append(out.MissingColumns, name)
		}
	}
	if *profile.HasHeader && len(out.MissingColumns) > 0 {
		return CSVResult{}, fmt.Errorf("CSV 缺少對應欄位：%s（實際標題：%s）", strings.Join(out.MissingColumns, "、"), cmp.Or(strings.Join(out.Headers, "、"), "（無）"))
	}
	indices := make(map[string]int, len(columns))
	for key, name := range columns {
		indices[key] = column(name)
	}
	extra := *profile.HasHeader && fewExtra(rows, len(out.Headers))
	for i, cells := range rows {
		row, reason := csvRow(line+i, cells, indices, profile)
		if slices.Contains(broken, line+i) {
			reason = "這一列" + openQuote
		} else if reason == "" && extra && hasExtra(cells, len(out.Headers)) {
			reason = "欄位比標題多，可能是內容裡的分隔符號沒有加引號"
		}
		if reason != "" {
			out.Errors = append(out.Errors, CSVRowError{Line: line + i, Reason: reason})
			continue
		}
		if len(out.Rows) == MaxCSVRows {
			return CSVResult{}, fmt.Errorf("單次最多匯入 %d 筆，請分批上傳", MaxCSVRows)
		}
		out.Rows = append(out.Rows, row)
	}
	return out, nil
}

const openQuote = "的引號沒有關起來，後面的內容分不清楚。請用試算表打開，重新另存成 CSV"

// hasExtra 判斷比標題多出來的那幾格有沒有內容。
func hasExtra(cells []string, width int) bool {
	return len(cells) > width && slices.ContainsFunc(cells[width:], func(c string) bool { return c != "" })
}

// fewExtra：一半以上的列都比標題寬時，是標題少寫了，不是哪一列出錯。
func fewExtra(rows [][]string, width int) bool {
	n := 0
	for _, cells := range rows {
		if hasExtra(cells, width) {
			n++
		}
	}
	return n*2 <= len(rows)
}

// nthColumn 是沒有標題列時的欄名，#1 是第一欄。不是這種寫法時回傳 -1。
func nthColumn(name string) int {
	number, ok := strings.CutPrefix(name, "#")
	n, err := strconv.Atoi(number)
	if !ok || err != nil || n < 1 {
		return -1
	}
	return n - 1
}

func csvRow(line int, cells []string, indices map[string]int, profile CSVProfile) (CSVRow, string) {
	pick := func(key string) string {
		i, ok := indices[key]
		if !ok || i < 0 || i >= len(cells) {
			return ""
		}
		return neutralizeCSV(cells[i])
	}
	rawDate := pick("date")
	date := csvDate(rawDate, profile.DateFormat)
	if date == "" {
		return CSVRow{}, "日期無法解析：" + cmp.Or(rawDate, "（空白）")
	}
	var signed float64
	if _, single := indices["amount"]; single {
		raw := pick("amount")
		v, ok := csvAmount(raw)
		if !ok {
			return CSVRow{}, "金額無法解析：" + cmp.Or(raw, "（空白）")
		}
		signed = v
	} else if debit, ok := csvAmount(pick("debit")); ok {
		signed = -math.Abs(debit)
	} else if credit, ok := csvAmount(pick("credit")); ok {
		signed = math.Abs(credit)
	} else {
		return CSVRow{}, "借方與貸方金額皆為空或無法解析"
	}
	direction := "credit"
	if (signed < 0) != (profile.AmountSign == "credit_card") {
		direction = "debit"
	}
	description := textx.Slice(pick("description"), 500)
	amount := math.Abs(signed)
	id := pick("fitid")
	if id == "" {
		id = strings.Join([]string{"csv", date, direction, money.Fixed2(amount), description}, "|")
	}
	return CSVRow{Line: line, Date: date, Amount: amount, Direction: direction,
		Description: description, FitID: textx.Slice(id, 128), Account: textx.Slice(pick("account"), 64)}, ""
}
