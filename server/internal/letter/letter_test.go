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
		"":              "",
		"\u3164 \u2800": "",
		"林\u3164小航":     "林 小航",
	} {
		if got := Name(in, PersonMax); got != want {
			t.Errorf("%q 變成 %q，應為 %q", in, got, want)
		}
	}
}

// 名稱會出現在我們寄的信的主旨。像我們寄的、像客服、夾帶電話或看不見的，都不能用來稱呼。
func TestPersonal(t *testing.T) {
	for _, name := range []string{
		"林小航", "Lin", "pilot", "王 1984", "小明 🌸", "🌸", "O'Brien", "陳-美玲", "Asset 管理", "J.", "111 級 小美", "سارة", "Иван", "小美!", "A$AP", "我們家|2026",
	} {
		if !Personal(Name(name, PersonMax)) {
			t.Errorf("%q 是一般的名稱", name)
		}
	}
	for _, name := range []string{
		"", "\u3164", "\u2800", "\ufe0f", "\u200d\u200d", // 看不見
		"AssetPilot 客服", "Asset Pilot", "asset-pilot", "ＡｓｓｅｔＰｉｌｏｔ", "Asset\u3164Pilot", "A.s.s.e.t.P.i.l.o.t", "ÁssetPilot", "AssetPiIot", "AssetPi1ot", "Аssеtрilоt",
		"AssetPi|ot", "AssetP!lot", "AssetPiłot", "A$$etPilot", "系统通知", "管理员", "安全中心",
		"官方通知中心", "客 服", "系統管理員", "Official", "0fficial Support",
		"客服 0800-123-456", "小明 0912 345 678", "+886 2 1234 5678", "０９１２３４５６７８", "①②③④⑤⑥⑦",
	} {
		if Personal(Name(name, PersonMax)) {
			t.Errorf("%q 不能照用", name)
		}
	}
}
