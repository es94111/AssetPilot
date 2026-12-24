package main

import (
	"archive/zip"
	"bytes"
	"encoding/csv"
	"encoding/json/jsontext"
	"encoding/json/v2"
	"errors"
	"fmt"
	"io"
	"maps"
	"reflect"
	"regexp"
	"slices"
	"strings"

	"github.com/cockroachdb/apd/v3"
	"github.com/xuri/excelize/v2"

	"github.com/es94111/AssetPilot/server/internal/parity"
)

// delta 是一個欄位的差異。old 與 new 只在兩邊都是數字時才有內容，其他只說明種類。
type delta struct {
	field, what string
	old, new    string
}

// decode 把回應轉成可以逐欄比較的內容。CSV 與 Excel 是列的陣列，資料包是每個檔案一項。
func decode(kind string, body []byte) (any, error) {
	switch kind {
	case "csv":
		reader := csv.NewReader(bytes.NewReader(bytes.TrimPrefix(body, []byte("\ufeff"))))
		reader.FieldsPerRecord = -1
		rows, err := reader.ReadAll()
		return sheet(rows), err
	case "xlsx":
		book, err := excelize.OpenReader(bytes.NewReader(body))
		if err != nil {
			return nil, err
		}
		defer func() { _ = book.Close() }()
		out := map[string]any{}
		for i, name := range book.GetSheetList() {
			rows, err := book.GetRows(name, excelize.Options{RawCellValue: true})
			if err != nil {
				return nil, err
			}
			out[fmt.Sprintf("工作表%d", i+1)] = sheet(rows)
		}
		return out, nil
	case "zip":
		return bundle(body)
	}
	var out any
	return out, json.Unmarshal(body, &out, parity.ExactNumbers)
}

// sheet 用第一列當欄位名稱。欄位名稱是程式固定的文字，不是使用者的資料。
func sheet(rows [][]string) any {
	out := []any{}
	for i, row := range rows {
		if i == 0 {
			continue
		}
		cells := map[string]any{}
		for c, value := range row {
			name := fmt.Sprintf("第 %d 欄", c+1)
			if c < len(rows[0]) {
				name = "「" + rows[0][c] + "」"
			}
			cells[name] = value
		}
		out = append(out, cells)
	}
	return out
}

func bundle(body []byte) (any, error) {
	archive, err := zip.NewReader(bytes.NewReader(body), int64(len(body)))
	if err != nil {
		return nil, err
	}
	out := map[string]any{}
	for _, f := range archive.File {
		if f.FileInfo().IsDir() {
			continue
		}
		in, err := f.Open()
		if err != nil {
			return nil, err
		}
		b, err := io.ReadAll(in)
		if err = errors.Join(err, in.Close()); err != nil {
			return nil, err
		}
		if !strings.HasSuffix(f.Name, ".json") {
			out[f.Name] = sum(b)
			continue
		}
		var value any
		if err := json.Unmarshal(b, &value, parity.ExactNumbers); err != nil {
			return nil, err
		}
		if m, ok := value.(map[string]any); ok && f.Name == "manifest.json" {
			delete(m, "exportedAt") // 匯出的時間
			delete(m, "appVersion") // 匯出時的版本，本來就不同
		}
		out[f.Name] = value
	}
	return out, nil
}

// differences 逐欄比較。陣列的每一項都有 id 時依 id 對齊，少一筆才不會讓後面全部變成差異。
func differences(field string, a, b any) []delta {
	if x, y, ok := numbers(field, a, b); ok {
		if x.Cmp(y) == 0 && kindOf(a) == kindOf(b) {
			if _, text := a.(string); text && a != b {
				return []delta{{field: field, what: "數字相同但寫法不同"}}
			}
			return nil
		}
		if x.Cmp(y) == 0 {
			return []delta{{field: field, what: "型別不同（" + kindOf(a) + " → " + kindOf(b) + "）"}}
		}
		return []delta{{field: field, what: "數字不同", old: x.Text('f'), new: y.Text('f')}}
	}
	switch x := a.(type) {
	case map[string]any:
		if y, ok := b.(map[string]any); ok {
			return objectDifferences(field, x, y)
		}
	case []any:
		if y, ok := b.([]any); ok {
			return listDifferences(field, x, y)
		}
	}
	if reflect.DeepEqual(a, b) {
		return nil
	}
	if kindOf(a) != kindOf(b) {
		return []delta{{field: field, what: "型別不同（" + kindOf(a) + " → " + kindOf(b) + "）"}}
	}
	return []delta{{field: field, what: kindOf(a) + "不同"}}
}

func objectDifferences(field string, x, y map[string]any) []delta {
	var out []delta
	keys := maps.Clone(x)
	maps.Copy(keys, y)
	for _, key := range slices.Sorted(maps.Keys(keys)) {
		at := field + "/" + safeName(key)
		before, had := x[key]
		after, has := y[key]
		switch {
		case !has:
			out = append(out, delta{field: at, what: "v7 沒有這個欄位"})
		case !had:
			out = append(out, delta{field: at, what: "v7 多了這個欄位"})
		default:
			out = append(out, differences(at, before, after)...)
		}
	}
	return out
}

func listDifferences(field string, x, y []any) []delta {
	left, right := byID(x), byID(y)
	if left == nil || right == nil {
		if out, ok := rowDifferences(field, x, y); ok {
			return out
		}
		if len(x) != len(y) {
			return []delta{{field: field, what: "筆數不同", old: fmt.Sprint(len(x)), new: fmt.Sprint(len(y))}}
		}
		var out []delta
		for i := range x {
			out = append(out, differences(fmt.Sprintf("%s[%d]", field, i+1), x[i], y[i])...)
		}
		return out
	}
	var out []delta
	if len(x) != len(y) {
		out = append(out, delta{field: field, what: "筆數不同", old: fmt.Sprint(len(x)), new: fmt.Sprint(len(y))})
	}
	var before, after []string // 兩邊都有的項目，用來比較順序
	for i, item := range x {
		id := idOf(item)
		if other, ok := right[id]; ok {
			before = append(before, id)
			out = append(out, differences(fmt.Sprintf("%s[%d]", field, i+1), item, other)...)
		} else {
			out = append(out, delta{field: fmt.Sprintf("%s[%d]", field, i+1), what: "v7 少了這一筆"})
		}
	}
	for i, item := range y {
		if id := idOf(item); left[id] != nil {
			after = append(after, id)
		} else {
			out = append(out, delta{field: fmt.Sprintf("%s[%d]", field, i+1), what: "v7 多了這一筆"})
		}
	}
	if !slices.Equal(before, after) {
		what := "同一天的順序不同"
		for i := range before {
			if dateOf(left[before[i]]) == "" || dateOf(left[before[i]]) != dateOf(right[after[i]]) {
				what = "順序不同"
			}
		}
		out = append(out, delta{field: field, what: what})
	}
	return out
}

// row 是 CSV 或 Excel 的一列。
type row = map[string]any

// rowDifferences 比較沒有識別碼的列。先配對完全相同的列，剩下的再依相同格數最多的配對，
// 改了一個數字才不會因為排序移動而讓很多列看起來都不同。
func rowDifferences(field string, x, y []any) ([]delta, bool) {
	key := func(item any) (string, bool) {
		cells, ok := item.(row)
		if !ok {
			return "", false
		}
		var b strings.Builder
		for _, name := range slices.Sorted(maps.Keys(cells)) {
			text, ok := cells[name].(string)
			if !ok {
				return "", false
			}
			fmt.Fprintf(&b, "%q%q", name, text)
		}
		return b.String(), true
	}
	at := map[string][]int{} // 每一種內容在 y 的位置
	for i, item := range y {
		k, ok := key(item)
		if !ok {
			return nil, false
		}
		at[k] = append(at[k], i)
	}
	var lost, extra []int
	moved, used := false, make([]bool, len(y))
	previous := -1
	for i, item := range x {
		k, ok := key(item)
		if !ok {
			return nil, false
		}
		if len(at[k]) == 0 {
			lost = append(lost, i)
			continue
		}
		moved = moved || at[k][0] < previous
		previous = at[k][0]
		used[previous], at[k] = true, at[k][1:]
	}
	for i := range y {
		if !used[i] {
			extra = append(extra, i)
		}
	}
	var out []delta
	if len(x) != len(y) {
		out = append(out, delta{field: field, what: "筆數不同", old: fmt.Sprint(len(x)), new: fmt.Sprint(len(y))})
	}
	for _, i := range lost {
		best, score := -1, 0
		for n, j := range extra {
			same := 0
			for name, value := range x[i].(row) {
				if y[j].(row)[name] == value {
					same++
				}
			}
			if same > score {
				best, score = n, same
			}
		}
		if best < 0 {
			out = append(out, delta{field: fmt.Sprintf("%s[%d]", field, i+1), what: "v7 少了這一筆"})
			continue
		}
		out = append(out, differences(fmt.Sprintf("%s[%d]", field, i+1), x[i], y[extra[best]])...)
		extra = slices.Delete(extra, best, best+1)
	}
	for _, i := range extra {
		out = append(out, delta{field: fmt.Sprintf("%s[%d]", field, i+1), what: "v7 多了這一筆"})
	}
	if len(out) == 0 && moved {
		out = append(out, delta{field: field, what: "順序不同"})
	}
	return out, true
}

func dateOf(item any) string {
	m, _ := item.(map[string]any)
	date, _ := m["date"].(string)
	return date
}

func idOf(item any) string {
	m, _ := item.(map[string]any)
	id, _ := m["id"].(string)
	return id
}

// byID 在每一項都有不同的 id 時建立索引，否則回傳 nil。
func byID(list []any) map[string]any {
	out := make(map[string]any, len(list))
	for _, item := range list {
		id := idOf(item)
		if id == "" || out[id] != nil {
			return nil
		}
		out[id] = item
	}
	return out
}

var plainNumber = regexp.MustCompile(`^-?\d{1,18}(\.\d{1,18})?$`)

// money 是用文字表示數字的欄位。備註與帳號也可能全是數字，不在這裡列出的一律不顯示內容。
var money = regexp.MustCompile(`(?i)(amount|balance|rate|price|cost|shares|fee|tax|total|value|subtotal|dividend|debt|principal|twd|金額|餘額|匯率|費率|價|股數|手續費|稅|成本|損益|股利|市值|報酬率)[A-Za-z（）()\p{Han}]*」?$`)

// numbers 在兩邊都是數字時回傳數值。
func numbers(field string, a, b any) (x, y *apd.Decimal, ok bool) {
	x, y = number(field, a), number(field, b)
	return x, y, x != nil && y != nil
}

func number(field string, v any) *apd.Decimal {
	text := ""
	switch n := v.(type) {
	case jsontext.Value:
		text = string(n)
	case string:
		if !plainNumber.MatchString(n) || !money.MatchString(field) {
			return nil
		}
		text = n
	default:
		return nil
	}
	d, _, err := apd.NewFromString(text)
	if err != nil {
		return nil
	}
	return d
}

func kindOf(v any) string {
	switch v := v.(type) {
	case nil:
		return "空值"
	case bool:
		return "是或否"
	case jsontext.Value:
		return "數字"
	case string:
		if v == "" {
			return "空白文字"
		}
		return "文字"
	case []any:
		return "清單"
	case map[string]any:
		return "物件"
	}
	return "內容"
}

var (
	fieldName = regexp.MustCompile(`^[a-z][A-Za-z0-9]*(_[a-z0-9]+)*$`)
	currency  = regexp.MustCompile(`^[A-Z]{3}$`)
	fixedName = regexp.MustCompile(`^(「.*」|第 \d+ 欄|工作表\d+|data/[a-z_]+\.json|manifest\.json|\d{4}(-\d{2}){0,2})$`)
	knownName = map[string]bool{} // 規格書裡出現過的欄位名稱
)

// safeName 決定欄位名稱能不能寫進報告。有些回應用使用者取的名稱當欄位，只放行規格書列出的名稱、幣別與日期。
func safeName(key string) string {
	if fixedName.MatchString(key) || currency.MatchString(key) || fieldName.MatchString(key) && (len(knownName) == 0 || knownName[key]) {
		return key
	}
	return "（名稱略）"
}

var specName = regexp.MustCompile(`(?m)^\s+(?:- )?"?([a-z][A-Za-z0-9_]*)"?:`)

// learnFields 由規格書收集固定的欄位名稱。
func learnFields(spec []byte) {
	for _, m := range specName.FindAllSubmatch(spec, -1) {
		knownName[string(m[1])] = true
	}
}
