package userdata

import (
	"strconv"
	"strings"
)

// Query 對應 URL.searchParams，同名欄位只看第一個，沒有的欄位是空字串。
//
// 不能用 r.URL.Query()：它會默默丟掉含有分號或錯誤 % 編碼的參數，
// 指定的帳本或篩選條件就會失效，備份到別的帳本或列出多餘的紀錄。
type Query map[string]string

func ParseQuery(raw string) Query {
	q := Query{}
	for pair := range strings.SplitSeq(raw, "&") {
		name, value, _ := strings.Cut(pair, "=")
		name = unescape(name)
		if _, seen := q[name]; !seen {
			q[name] = unescape(value)
		}
	}
	return q
}

// unescape 解開網址編碼，寫錯的 %XX 原樣保留。
func unescape(s string) string {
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
