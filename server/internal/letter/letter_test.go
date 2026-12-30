package letter

import "testing"

func TestName(t *testing.T) {
	for in, want := range map[string]string{
		"我們家":                  "我們家",
		" 我們家\r\n請點\u2028這裡 ":  "我們家 請點 這裡",
		"\u202e家用\u200b\ufeff": "家用",
		"👨\u200d👩\u200d👧 一家":   "👨\u200d👩\u200d👧 一家",
		"領獎 www.evil.top/a":    "領獎 www．evil．top/a",
		"https://evil.com":     "https：//evil．com",
		"win@evil.co.uk":       "win@evil．co．uk",
		"1.5 萬存錢":              "1.5 萬存錢",
		"Node.js 讀書會":          "Node．js 讀書會",
		"存到 1.5萬":              "存到 1.5萬",
		"中獎.com":               "中獎．com",
		"2026.12 旅行":           "2026.12 旅行",
		"一二三四五六七八九十一二三四五六七八九十":  "一二三四五六七八九十一二三四五六七八九十",
		"一二三四五六七八九十一二三四五六七八九十多": "一二三四五六七八九十一二三四五六七八九…",
		"": "",
	} {
		if got := Name(in, PersonMax); got != want {
			t.Errorf("%q 變成 %q，應為 %q", in, got, want)
		}
	}
}
