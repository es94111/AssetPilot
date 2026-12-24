package reconciliation

import (
	"bytes"
	"encoding/json/jsontext"
	"errors"
	"io"
	"slices"
	"strconv"

	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/store"
)

// object 是保留欄位順序的 JSON 物件。
//
// 欄位設定存進資料庫的文字要和 JSON.stringify(profile) 逐字相同，缺欄訊息也依欄位順序列出，
// jsin.Read 解出來的 map 沒有順序，所以這裡另外解析。其他值的型別和 jsin 相同，物件是 *object。
type object struct {
	names  []string
	values map[string]any
}

// get 對應 body.name，沒有這個欄位或不是物件時是 nil。
func (o *object) get(name string) any {
	if o == nil {
		return nil
	}
	return o.values[name]
}

func (o *object) set(name string, v any) {
	if _, ok := o.values[name]; !ok { // 重複欄位的位置照第一次，內容取最後一次
		o.names = append(o.names, name)
	}
	o.values[name] = v
}

// arrayIndex 判斷名稱是不是 JavaScript 的整數鍵，這種欄位一律由小到大排在最前面。
func arrayIndex(name string) (int64, bool) {
	n, err := strconv.ParseInt(name, 10, 64)
	return n, err == nil && n >= 0 && n < 1<<32-1 && strconv.FormatInt(n, 10) == name
}

func (o *object) sort() {
	slices.SortStableFunc(o.names, func(a, b string) int {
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
}

// parseJSON 對應 JSON.parse。
func parseJSON(raw []byte) (any, error) {
	dec := jsontext.NewDecoder(bytes.NewReader(raw), jsontext.AllowDuplicateNames(true), jsontext.AllowInvalidUTF8(true))
	v, err := readValue(dec)
	if err != nil {
		return nil, err
	}
	if _, err := dec.ReadToken(); !errors.Is(err, io.EOF) {
		return nil, errors.New("JSON 後面還有其他內容")
	}
	return v, nil
}

func readValue(dec *jsontext.Decoder) (any, error) {
	switch dec.PeekKind() {
	case '{':
		if _, err := dec.ReadToken(); err != nil {
			return nil, err
		}
		o := &object{values: map[string]any{}}
		for dec.PeekKind() == '"' {
			token, err := dec.ReadToken()
			if err != nil {
				return nil, err
			}
			name := token.String() // 讀下一個值之後 token 就失效
			v, err := readValue(dec)
			if err != nil {
				return nil, err
			}
			o.set(name, v)
		}
		o.sort()
		_, err := dec.ReadToken()
		return o, err
	case '[':
		if _, err := dec.ReadToken(); err != nil {
			return nil, err
		}
		list := []any{}
		for dec.PeekKind() != ']' {
			v, err := readValue(dec)
			if err != nil {
				return nil, err
			}
			list = append(list, v)
		}
		_, err := dec.ReadToken()
		return list, err
	case '0':
		raw, err := dec.ReadValue()
		if err != nil {
			return nil, err
		}
		f, _ := strconv.ParseFloat(string(raw), 64) // 太大時是 Infinity，和 JavaScript 相同
		return f, nil
	}
	token, err := dec.ReadToken()
	if err != nil {
		return nil, err
	}
	switch token.Kind() {
	case '"':
		return token.String(), nil
	case 't', 'f':
		return token.Bool(), nil
	}
	return nil, nil
}

// appendJSON 對應 JSON.stringify(v)。
func appendJSON(out []byte, v any) []byte {
	switch x := v.(type) {
	case *object:
		out = append(out, '{')
		for i, name := range x.names {
			if i > 0 {
				out = append(out, ',')
			}
			out = append(appendJSON(out, name), ':')
			out = appendJSON(out, x.values[name])
		}
		return append(out, '}')
	case []any:
		out = append(out, '[')
		for i, item := range x {
			if i > 0 {
				out = append(out, ',')
			}
			out = appendJSON(out, item)
		}
		return append(out, ']')
	case string:
		out, _ = jsontext.AppendQuote(out, x) // 內容已經是合法的 UTF-8，不會出錯
		return out
	case float64:
		return append(out, store.JSNumber(x)...)
	case bool:
		return strconv.AppendBool(out, x)
	}
	return append(out, "null"...)
}

// textOr 對應 String(v || "")，陣列與物件也照 JavaScript 轉成文字。
func textOr(v any) string {
	if !jsin.Truthy(v) {
		return ""
	}
	return jsin.Text(v)
}

// number 對應 Number(v)。陣列和 JavaScript 一樣先轉成文字，例如 [3] 是 3。
func number(v any) float64 {
	if list, ok := v.([]any); ok {
		return jsin.Number(jsin.Text(list))
	}
	return jsin.Number(v)
}
