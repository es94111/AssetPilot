package parity

import (
	"encoding/json/jsontext"
	"fmt"
	"slices"
	"strings"
	"time"

	"github.com/cockroachdb/apd/v3"

	"github.com/es94111/AssetPilot/server/internal/textx"
)

// 差異訊息只描述型別、長度和不同的位置，不印出值。回應可能帶有憑證或個人資料。

// openHeaders 的值由程式固定寫出，不含網址、檔名或權杖，可以直接列出來。
var openHeaders = []string{"Content-Type", "Retry-After", "Cache-Control", "Www-Authenticate", "Access-Control-Allow-Origin"}

func describe(v any) string {
	switch x := v.(type) {
	case missing:
		return "沒有這個欄位"
	case nil:
		return "null"
	case bool:
		return fmt.Sprintf("布林 %t", x)
	case jsontext.Value:
		d, _, err := apd.NewFromString(string(x))
		if err != nil {
			return "數字"
		}
		if d.Reduce(d); d.Exponent < 0 {
			return fmt.Sprintf("數字（小數 %d 位）", -d.Exponent)
		}
		return "數字（整數）"
	case string:
		if x == "" {
			return "空字串"
		}
		if _, err := time.Parse(time.RFC3339Nano, x); err == nil {
			return "時間字串"
		}
		return fmt.Sprintf("字串（%d 字）", textx.Len(x))
	case map[string]any:
		return fmt.Sprintf("物件（%d 個欄位）", len(x))
	case []any:
		return fmt.Sprintf("陣列（%d 筆）", len(x))
	}
	return fmt.Sprintf("%T", v)
}

// contrast 說明兩站的值差在哪裡。
func contrast(leftName string, left any, rightName string, right any) string {
	a, b := describe(left), describe(right)
	text := fmt.Sprintf("%s=%s %s=%s", leftName, a, rightName, b)
	if x, ok := left.(string); ok {
		if y, ok := right.(string); ok {
			text += fmt.Sprintf("，從第 %d 個字開始不同", firstDifference(x, y))
		}
	} else if a == b {
		text += "，但值不同"
	}
	return text
}

func firstDifference(a, b string) int {
	x, y := []rune(a), []rune(b)
	for i := range min(len(x), len(y)) {
		if x[i] != y[i] {
			return i + 1
		}
	}
	return min(len(x), len(y)) + 1
}

func contrastHeader(name, leftName string, left []string, rightName string, right []string) string {
	show := func(values []string) string {
		switch {
		case len(values) == 0:
			return "沒有"
		case slices.Contains(openHeaders, name):
			return fmt.Sprintf("%q", strings.Join(values, ", "))
		}
		return fmt.Sprintf("%d 個值（內容不列出）", len(values))
	}
	return fmt.Sprintf("標頭 %s：%s=%s %s=%s", name, leftName, show(left), rightName, show(right))
}
