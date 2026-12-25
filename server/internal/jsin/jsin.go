// Package jsin 重現 JavaScript 讀取請求內容時的寬鬆轉型。
//
// 現有網頁與手機 App 有些欄位送數字、有些送字串，Node 用 Number()、String()
// 照單全收。若 Go 直接解到有型別的 struct，"100" 會變成 400 錯誤。
package jsin

import (
	"encoding/json"
	"io"
	"math"
	"math/big"
	"regexp"
	"strconv"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

type Body map[string]any

var clientRef = regexp.MustCompile(`\A[a-f0-9]{32}\z`)

// BadClientRef 是 clientRef 格式不對時的說明。不能當成沒有送，否則重送就會多記一次。
const BadClientRef = "clientRef 須為 32 個小寫十六進位字元"

// ClientRef 讀取重送用的識別碼。沒有送時是空字串，格式不對時 ok 是 false。
func (b Body) ClientRef() (ref string, ok bool) {
	v := b["clientRef"]
	if v == nil || v == "" {
		return "", true
	}
	ref, _ = v.(string)
	return ref, clientRef.MatchString(ref)
}

// Read 對應 request.json().catch(() => ({}))：格式錯誤時回傳空物件。
// limit 是位元組上限，避免過大的請求吃光記憶體。
//
// 這裡刻意用第 1 版 encoding/json：重複欄位以最後一個為準、壞字元換成 U+FFFD，
// 和 JavaScript 相同。json/v2 遇到重複欄位會報錯，放寬後則會把兩個值合併。
func Read(r io.Reader, limit int64) Body {
	b, err := io.ReadAll(io.LimitReader(r, limit))
	var out Body
	if err != nil || json.Unmarshal(b, &out) != nil || out == nil {
		return Body{}
	}
	return out
}

var decimalLiteral = regexp.MustCompile(`^[+-]?(\d+\.?\d*|\.\d+)([eE][+-]?\d+)?$`)

// IsSpace 對應 JavaScript 的空白字元，包含 U+FEFF，不含 U+0085。
func IsSpace(r rune) bool { return textx.IsSpace(r) }

// Trim 對應 JavaScript 的 String.trim()。
func Trim(s string) string { return textx.Trim(s) }

// Number 對應 Number(v)。欄位不存在（undefined）請先用 _, ok := body[k] 判斷。
func Number(v any) float64 {
	switch x := v.(type) {
	case nil:
		return 0
	case bool:
		if x {
			return 1
		}
		return 0
	case float64:
		return x
	case string:
		s := Trim(x)
		switch {
		case s == "":
			return 0
		case s == "Infinity" || s == "+Infinity":
			return math.Inf(1)
		case s == "-Infinity":
			return math.Inf(-1)
		case decimalLiteral.MatchString(s):
			f, _ := strconv.ParseFloat(s, 64)
			return f
		case len(s) > 2 && s[0] == '0' && strings.ContainsRune("xXoObB", rune(s[1])) && !strings.Contains(s, "_"):
			if n, ok := new(big.Int).SetString(s, 0); ok {
				f, _ := new(big.Float).SetInt(n).Float64()
				return f
			}
		}
	}
	return math.NaN()
}

// String 對應 String(v || "")。
func String(v any) string {
	switch x := v.(type) {
	case string:
		return x
	case bool:
		if x {
			return "true"
		}
	case float64:
		if x != 0 && !math.IsNaN(x) {
			return string(store.JSNumber(x))
		}
	}
	return ""
}

// Truthy 對應 if (v)。
func Truthy(v any) bool {
	switch x := v.(type) {
	case nil:
		return false
	case bool:
		return x
	case float64:
		return x != 0 && !math.IsNaN(x)
	case string:
		return x != ""
	}
	return true
}
