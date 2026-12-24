package jsin

import (
	"math"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/store"
)

// Text 對應 String(v)，用於 JSON 解碼後的值。
//
// 和 String 不同：null、false、0 會變成 "null"、"false"、"0"，不是空字串。
// 欄位不存在（undefined）請先用 _, ok := body[k] 判斷。
func Text(v any) string {
	switch x := v.(type) {
	case nil:
		return "null"
	case string:
		return x
	case bool:
		if x {
			return "true"
		}
		return "false"
	case float64:
		switch {
		case math.IsNaN(x):
			return "NaN"
		case math.IsInf(x, 1):
			return "Infinity"
		case math.IsInf(x, -1):
			return "-Infinity"
		}
		return string(store.JSNumber(x))
	case []any:
		parts := make([]string, len(x))
		for i, item := range x {
			if item != nil { // 陣列裡的 null 是空字串
				parts[i] = Text(item)
			}
		}
		return strings.Join(parts, ",")
	}
	return "[object Object]"
}
