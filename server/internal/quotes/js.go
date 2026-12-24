package quotes

import (
	"errors"
	"math"
	"regexp"
	"strconv"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

// errShape 代表 Node 會在這裡丟出 TypeError，例如對數字呼叫 replace。
// 呼叫的地方和 Node 的 catch 一樣，當成這次查不到。
var errShape = errors.New("回應的欄位型別不正確")

// missing 代表 JSON 沒有這個欄位（undefined）。Node 輸出 JSON 時會略過它，和 null 不同。
type missing struct{}

func field(v any, name string) any {
	object, _ := v.(map[string]any)
	if value, ok := object[name]; ok {
		return value
	}
	return missing{}
}

func truthy(v any) bool { return v != missing{} && jsin.Truthy(v) }

// at 對應 v?.a?.[0]?.b，路徑不存在時是 nil。
func at(v any, path ...any) any {
	for _, step := range path {
		switch key := step.(type) {
		case string:
			object, _ := v.(map[string]any)
			v = object[key]
		case int:
			list, _ := v.([]any)
			if key >= len(list) {
				return nil
			}
			v = list[key]
		}
	}
	return v
}

func list(v any) []any {
	items, _ := v.([]any)
	return items
}

var (
	floatPrefix = regexp.MustCompile(`^[+-]?(Infinity|(\d+\.?\d*|\.\d+)([eE][+-]?\d+)?)`)
	intPrefix   = regexp.MustCompile(`^[+-]?\d+`)
)

// parseFloat 對應 parseFloat(v) || 0：取開頭看得懂的數字，"--" 之類的內容是 0。
func parseFloat(v any) float64 {
	if n, ok := v.(float64); ok {
		return n
	}
	s, _ := v.(string)
	n, err := strconv.ParseFloat(floatPrefix.FindString(textx.Trim(s)), 64)
	if err != nil && !math.IsInf(n, 0) {
		return 0
	}
	return n
}

// parseInt 對應 parseInt(v)，看不懂時 ok 為 false。
func parseInt(v any) (n float64, ok bool) {
	if f, isNumber := v.(float64); isNumber {
		return math.Trunc(f), true
	}
	s, _ := v.(string)
	n, err := strconv.ParseFloat(intPrefix.FindString(textx.Trim(s)), 64)
	return n, err == nil
}

// amount 對應 toN：去掉千分位逗號再轉成數字。空值是 0，數字型別在 Node 會丟出 TypeError。
func amount(v any) (float64, error) {
	if !truthy(v) {
		return 0, nil
	}
	s, ok := v.(string)
	if !ok {
		return 0, errShape
	}
	return parseFloat(strings.ReplaceAll(s, ",", "")), nil
}
