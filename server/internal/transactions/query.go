package transactions

import (
	"math"
	"strconv"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/jsin"
)

// query 對應 URLSearchParams。不能用 r.URL.Query()：它會默默丟掉含有分號或錯誤 % 編碼的參數，
// 篩選條件不見了，清單就會多出不該有的交易。
type query string

// get 對應 searchParams.get(name) || ""，同名參數取第一個。
func (q query) get(name string) string {
	for pair := range strings.SplitSeq(string(q), "&") {
		if key, value, _ := strings.Cut(pair, "="); decodeForm(key) == name {
			return decodeForm(value)
		}
	}
	return ""
}

func decodeForm(s string) string {
	out := make([]byte, 0, len(s))
	for i := 0; i < len(s); i++ {
		c := s[i]
		if c == '+' {
			c = ' '
		} else if c == '%' && i+2 < len(s) {
			if n, err := strconv.ParseUint(s[i+1:i+3], 16, 8); err == nil {
				c = byte(n)
				i += 2
			}
		}
		out = append(out, c)
	}
	return strings.ToValidUTF8(string(out), "\ufffd")
}

// parseInt 對應 parseInt(s, 10)：只讀開頭的整數，沒有數字時回傳 NaN。
func parseInt(s string) float64 {
	s = strings.TrimLeftFunc(s, jsin.IsSpace)
	end := 0
	if s != "" && (s[0] == '+' || s[0] == '-') {
		end = 1
	}
	digits := end
	for end < len(s) && s[end] >= '0' && s[end] <= '9' {
		end++
	}
	if end == digits {
		return math.NaN()
	}
	n, _ := strconv.ParseFloat(s[:end], 64) // 太大時是無限大，和 JavaScript 相同
	return n
}
