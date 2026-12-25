package imports

import (
	"bytes"
	"encoding/json/jsontext"
	"encoding/json/v2"
	"io"
	"math"
	"net/http"
	"regexp"
	"slices"
	"strconv"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

// maxImportBody 和入口的上限相同，超過的請求在入口就回 413。
const maxImportBody = 10 << 20

type rowError struct {
	Row    int    `json:"row"`
	Reason string `json:"reason"`
}

// rejected 收集不寫入的資料列。
type rejected struct {
	skipped int
	errors  []rowError
}

// add 記下一列錯誤。idx 從 0 起算，加上標題列後才是檔案裡的列號。
func (r *rejected) add(idx int, reason string) {
	r.errors = append(r.errors, rowError{idx + 2, reason})
	r.skipped++
}

// list 是全部的錯誤。畫面要顯示有幾筆，也要讓人看得到每一筆，所以不截短。
func (r *rejected) list() []rowError { return append([]rowError{}, r.errors...) }

// nullRowError 是資料列為 null 時的錯誤。Node 讀取欄位會直接拋出，整批失敗，文字也會出現在回應裡。
type nullRowError struct{ key string }

func (e nullRowError) Error() string {
	return "Cannot read properties of null (reading '" + e.key + "')"
}

type input struct {
	rows       []any
	autoCreate bool
	columns    []string // 第一列的欄位名稱
}

// readInput 讀取請求內容並檢查筆數，順序和 Node 相同。
func readInput(r *http.Request) (input, error) {
	raw, err := io.ReadAll(io.LimitReader(r.Body, maxImportBody))
	if err != nil {
		return input{}, httpapi.Reject(http.StatusBadRequest, "無有效資料")
	}
	body := jsin.Read(strings.NewReader(string(raw)), maxImportBody)
	rows, _ := body["rows"].([]any)
	if len(rows) == 0 {
		return input{}, httpapi.Reject(http.StatusBadRequest, "無有效資料")
	}
	if len(rows) > MaxCSVRows {
		return input{}, httpapi.Reject(http.StatusRequestEntityTooLarge,
			"單次最多匯入 "+strconv.Itoa(MaxCSVRows)+" 筆，請分批上傳")
	}
	if row := nulRow(raw, rows); row > 0 {
		return input{}, httpapi.Reject(http.StatusBadRequest, NulMessage(row))
	}
	return input{rows, jsin.Truthy(body["autoCreate"]), firstRowColumns(raw)}, nil
}

// NulMessage 說明檔案的哪一列有空字元。
func NulMessage(row int) string {
	return "第 " + strconv.Itoa(row) + " 列含有空字元，檔案可能已經損壞。請用試算表重新另存成 CSV，再匯入一次"
}

func nulRow(raw []byte, rows []any) int {
	if !bytes.Contains(raw, []byte(`\u0000`)) { // JSON 只能這樣寫空字元
		return 0
	}
	return NulRow(rows)
}

// NulRow 找出第一個有空字元的列，回傳檔案裡的列號，沒有時是 0。資料庫存不下空字元，整批會失敗。
func NulRow(rows []any) int {
	if i := slices.IndexFunc(rows, hasNul); i >= 0 {
		return i + 2
	}
	return 0
}

func hasNul(v any) bool {
	switch x := v.(type) {
	case string:
		return strings.ContainsRune(x, 0)
	case []any:
		return slices.ContainsFunc(x, hasNul)
	case map[string]any:
		for name, value := range x {
			if strings.ContainsRune(name, 0) || hasNul(value) {
				return true
			}
		}
	}
	return false
}

// firstRowColumns 對應 Object.keys(rows[0])：整數名稱由小到大排在最前面，其餘照出現順序。
// jsin 解出來的 map 沒有順序，所以從原文再讀一次。raw 已經確認是合法的 JSON。
func firstRowColumns(raw []byte) []string {
	lenient := []json.Options{jsontext.AllowDuplicateNames(true), jsontext.AllowInvalidUTF8(true)}
	var body struct {
		Rows jsontext.Value `json:"rows"`
	}
	if json.Unmarshal(raw, &body, lenient...) != nil {
		return nil
	}
	dec := jsontext.NewDecoder(strings.NewReader(string(body.Rows)), lenient...)
	if _, err := dec.ReadToken(); err != nil { // 陣列開頭
		return nil
	}
	var names []string
	seen := make(map[string]bool)
	add := func(name string) {
		if !seen[name] {
			seen[name] = true
			names = append(names, name)
		}
	}
	switch dec.PeekKind() {
	case '[':
		var items []jsontext.Value
		if json.UnmarshalDecode(dec, &items) != nil {
			return nil
		}
		for i := range items {
			names = append(names, strconv.Itoa(i))
		}
		return names
	case '{':
		if _, err := dec.ReadToken(); err != nil {
			return nil
		}
		for dec.PeekKind() == '"' {
			token, err := dec.ReadToken()
			if err != nil {
				return nil
			}
			add(token.String())
			if dec.SkipValue() != nil {
				return nil
			}
		}
	}
	slices.SortStableFunc(names, func(a, b string) int {
		x, xOK := arrayIndex(a)
		y, yOK := arrayIndex(b)
		switch {
		case xOK && yOK:
			return int(x - y)
		case xOK:
			return -1
		case yOK:
			return 1
		}
		return 0
	})
	return names
}

// arrayIndex 判斷名稱是不是 JavaScript 的整數鍵（0 到 2^32-2，沒有多餘的 0）。
func arrayIndex(name string) (int64, bool) {
	n, err := strconv.ParseInt(name, 10, 64)
	return n, err == nil && n >= 0 && n < 1<<32-1 && strconv.FormatInt(n, 10) == name
}

// cell 回傳第一個有內容的欄位，都沒有時是空字串。0 與 false 算有內容。
// 呼叫前要先擋下 null 的資料列。資料列不是物件時每個欄位都當成沒有。
func cell(row any, keys ...string) any {
	fields, _ := row.(map[string]any)
	for _, key := range keys {
		if v := fields[key]; v != nil && v != "" {
			return v
		}
	}
	return ""
}

// textOr 對應 String(cell || fallback)。
func textOr(v any, fallback string) string {
	if !jsin.Truthy(v) {
		return fallback
	}
	return jsin.Text(v)
}

// number 對應 Number(v)。陣列和 JavaScript 一樣先轉成文字，例如 [30] 是 30。
func number(v any) float64 {
	if list, ok := v.([]any); ok {
		return jsin.Number(jsin.Text(list))
	}
	return jsin.Number(v)
}

// grouped 是每三位一個逗號的寫法。試算表把匯出檔另存成 CSV 時，金額會變成「1,234.00」。
var grouped = regexp.MustCompile(`^[+-]?\d{1,3}(?:,\d{3})+(?:\.\d*)?$`)

// parseNumber 讀出一個數字，可以有千分位逗號。逗號位置不對時 ok 是 false，不能猜使用者的意思：
// 「1,23」可能是少打一個數字，也可能是把逗號當成小數點。
func parseNumber(v any) (n float64, ok bool) {
	s, isText := v.(string)
	if !isText || !strings.Contains(s, ",") {
		return number(v), true
	}
	if s = jsin.Trim(s); !grouped.MatchString(s) {
		return math.NaN(), false
	}
	return jsin.Number(strings.ReplaceAll(s, ",", "")), true
}

// numbers 讀出一列的數字，記下第一個逗號位置不對的。
type numbers struct{ problem string }

func (n *numbers) read(v any) float64 {
	f, ok := parseNumber(v)
	if !ok && n.problem == "" {
		n.problem = "「" + textx.Slice(jsin.Text(v), 40) + "」不是有效的數字，千分位逗號要每三位一個"
	}
	return f
}

// or 沒有填寫時回傳 fallback。
func (n *numbers) or(v any, fallback float64) float64 {
	if v == "" {
		return fallback
	}
	return n.read(v)
}

func parseBool(v any) int64 {
	switch strings.ToLower(jsin.Trim(textOr(v, ""))) {
	case "1", "true", "yes", "y", "是":
		return 1
	}
	return 0
}

// numeric 是寫進 NUMERIC 欄位的文字，和 Node 送給 PostgreSQL 的相同。
func numeric(f float64) string { return string(store.JSNumber(f)) }

// column 取出每一列的同一個欄位，給批次寫入的陣列參數使用。
func column[T, U any](rows []T, field func(T) U) []U {
	out := make([]U, len(rows))
	for i, row := range rows {
		out[i] = field(row)
	}
	return out
}
