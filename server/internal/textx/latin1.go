package textx

import "unicode/utf8"

// FromLatin1 把標頭的原始位元組讀成 Latin-1，和 Node 的 request.headers.get() 相同。
//
// 標頭可以帶任意位元組，不是合法 UTF-8 的文字會被 PostgreSQL 拒絕，
// 讓稽核寫不進去。要存進資料庫或拿來查詢的標頭都要先經過這裡。
func FromLatin1(s string) string {
	ascii := true
	for i := range len(s) {
		ascii = ascii && s[i] < utf8.RuneSelf
	}
	if ascii {
		return s
	}
	out := make([]rune, len(s))
	for i := range len(s) {
		out[i] = rune(s[i])
	}
	return string(out)
}
