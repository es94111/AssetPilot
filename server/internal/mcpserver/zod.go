package mcpserver

import (
	"encoding/json/jsontext"
	"encoding/json/v2"
	"fmt"
	"maps"
	"math"
	"slices"
	"strings"
)

// 這個檔案重現 Node 用 Zod 檢查請求時的規則與錯誤文字。
//
// 錯誤文字會原樣送到 AI 工具，模型靠它知道哪個參數寫錯、該怎麼改，所以逐字相同。
// 只有這個端點用得到的規則，不是通用的檢查工具。

// issue 是一個不符合的地方。
type issue struct {
	Expected string   `json:"expected,omitzero"`
	Code     string   `json:"code"`
	Received string   `json:"received,omitzero"` // 只有不能當成數字的 Infinity 才有
	Values   []string `json:"values,omitzero"`
	Path     []any    `json:"path"`
	Message  string   `json:"message"`
}

// maxIssues 對應 MAX_ISSUES，陣列與名稱對照表累積這麼多錯誤就不再往下檢查。
const maxIssues = 10

const maxSafeInteger = 1<<53 - 1

// undefined 代表沒有這個欄位，和 null 不同。
type undefined struct{}

// check 檢查一個值，沒有問題時回傳 nil。
type check func(v any, path []any) []issue

func typeName(v any) string {
	switch v.(type) {
	case undefined:
		return "undefined"
	case nil:
		return "null"
	case bool:
		return "boolean"
	case float64:
		return "number"
	case string:
		return "string"
	case []any:
		return "array"
	}
	return "object"
}

func wrongType(want string, v any, path []any) []issue {
	return []issue{{Expected: want, Code: "invalid_type", Path: path, Message: "Invalid input: expected " + want + ", received " + typeName(v)}}
}

func aString(v any, path []any) []issue {
	if _, ok := v.(string); !ok {
		return wrongType("string", v, path)
	}
	return nil
}

func aBoolean(v any, path []any) []issue {
	if _, ok := v.(bool); !ok {
		return wrongType("boolean", v, path)
	}
	return nil
}

func aNumber(v any, path []any) []issue {
	n, ok := v.(float64)
	if !ok {
		return wrongType("number", v, path)
	}
	if math.IsInf(n, 0) { // 1e400 在 JavaScript 是 Infinity
		name := jsText(n)
		return []issue{{Expected: "number", Code: "invalid_type", Received: name, Path: path, Message: "Invalid input: expected number, received " + name}}
	}
	return nil
}

// positiveInteger 對應 z.number().int().min(1)。
func positiveInteger(v any, path []any) []issue {
	if bad := aNumber(v, path); bad != nil {
		return bad
	}
	n := v.(float64)
	small := issue{Code: "too_small", Path: path, Message: "Too small: expected number to be >=1"}
	switch {
	case n != math.Trunc(n):
		return []issue{{Expected: "int", Code: "invalid_type", Path: path, Message: "Invalid input: expected int, received number"}}
	case n > maxSafeInteger:
		return []issue{{Code: "too_big", Path: path, Message: fmt.Sprintf("Too big: expected int to be <=%d", maxSafeInteger)}}
	case n < -maxSafeInteger:
		return []issue{{Code: "too_small", Path: path, Message: fmt.Sprintf("Too small: expected int to be >=-%d", maxSafeInteger)}, small}
	case n < 1:
		return []issue{small}
	}
	return nil
}

func oneOf(values ...string) check {
	message := `Invalid option: expected one of "` + strings.Join(values, `"|"`) + `"`
	return func(v any, path []any) []issue {
		if s, ok := v.(string); ok && slices.Contains(values, s) {
			return nil
		}
		return []issue{{Code: "invalid_value", Values: values, Path: path, Message: message}}
	}
}

// numberOrString 對應 z.union([z.number(), z.string()])。
func numberOrString(v any, path []any) []issue {
	if aNumber(v, path) == nil || aString(v, path) == nil {
		return nil
	}
	return []issue{{Code: "invalid_union", Path: path, Message: "Invalid input"}}
}

// anyObject 對應 AssertObjectSchema，陣列也算物件。
func anyObject(v any, path []any) []issue {
	if name := typeName(v); name != "object" && name != "array" {
		return []issue{{Code: "custom", Path: path, Message: "Invalid input"}}
	}
	return nil
}

func optional(c check) check {
	return func(v any, path []any) []issue {
		if v == (undefined{}) {
			return nil
		}
		return c(v, path)
	}
}

type member struct {
	name string
	check
}

// object 檢查列出的欄位，其他欄位不管。
func object(members ...member) check {
	return func(v any, path []any) []issue {
		fields, ok := v.(map[string]any)
		if !ok {
			return wrongType("object", v, path)
		}
		var out []issue
		for _, m := range members {
			out = append(out, m.check(at(fields, m.name), join(path, m.name))...)
		}
		return out
	}
}

// at 取出欄位，沒有時是 undefined。
func at(fields map[string]any, name string) any {
	if v, ok := fields[name]; ok {
		return v
	}
	return undefined{}
}

// record 是名稱不固定的物件，item 是 nil 時不檢查內容。
func record(item check) check {
	return func(v any, path []any) []issue {
		fields, ok := v.(map[string]any)
		if !ok {
			return wrongType("record", v, path)
		}
		var out []issue
		if item != nil {
			for _, name := range slices.Sorted(maps.Keys(fields)) {
				if len(out) >= maxIssues {
					break
				}
				out = append(out, item(fields[name], join(path, name))...)
			}
		}
		return out
	}
}

func list(item check) check {
	return func(v any, path []any) []issue {
		items, ok := v.([]any)
		if !ok {
			return wrongType("array", v, path)
		}
		var out []issue
		for i, v := range items {
			if len(out) >= maxIssues {
				break
			}
			out = append(out, item(v, join(path, i))...)
		}
		return out
	}
}

// both 對應 z.intersection，兩邊的錯誤都要列出。
func both(a, b check) check {
	return func(v any, path []any) []issue { return append(a(v, path), b(v, path)...) }
}

func join(path []any, last any) []any { return append(slices.Clip(path), last) }

// zodMessage 對應 ZodError 的 message。
func zodMessage(issues []issue) string {
	b, err := json.Marshal(issues, jsontext.WithIndent("  "))
	if err != nil {
		return "Invalid input"
	}
	return string(b)
}

// toolMessage 對應 getParseErrorMessage，一行一個錯誤。這裡只會有一層的欄位名稱。
func toolMessage(issues []issue) string {
	lines := make([]string, len(issues))
	for i, issue := range issues {
		lines[i] = issue.Message
		if len(issue.Path) > 0 {
			lines[i] += fmt.Sprintf(" at %v", issue.Path[0])
		}
	}
	return strings.Join(lines, "\n")
}
