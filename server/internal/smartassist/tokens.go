package smartassist

import (
	"golang.org/x/text/cases"
	"golang.org/x/text/language"

	"github.com/es94111/AssetPilot/server/internal/textx"
)

// lower 對應 toLowerCase()。strings.ToLower 逐字轉換，İ 和字尾的 Σ 結果不同。
func lower(s string) string { return cases.Lower(language.Und).String(s) }

func isCJK(r rune) bool {
	return r >= 0x3400 && r <= 0x4dbf || r >= 0x4e00 && r <= 0x9fff || r >= 0x3040 && r <= 0x30ff ||
		r >= 0xff66 && r <= 0xff9f || r >= 0x1100 && r <= 0x11ff || r >= 0x3130 && r <= 0x318f || r >= 0xac00 && r <= 0xd7af
}

// tokenize 對應 tokenizeNote，回傳不重複的詞彙。
//
// 連續的英文字母與數字是一個詞。中日韓文字取單字與相鄰兩字，「早餐店」才能和「早餐」對上。
func tokenize(note string) []string {
	var out []string
	seen := map[string]bool{}
	add := func(token string) {
		if token != "" && !seen[token] {
			seen[token] = true
			out = append(out, token)
		}
	}
	word, previous := "", ""
	for _, r := range textx.Slice(lower(note), 200) {
		switch {
		case isCJK(r):
			add(word)
			add(string(r))
			if previous != "" {
				add(previous + string(r))
			}
			word, previous = "", string(r)
		case r >= '0' && r <= '9' || r >= 'a' && r <= 'z':
			word, previous = word+string(r), ""
		default:
			add(word)
			word, previous = "", ""
		}
	}
	add(word)
	return out
}

// similarity 對應 diceCoefficient：共同詞彙的兩倍除以兩邊的詞彙數。a 和 b 都不含重複的詞。
func similarity(a map[string]bool, b []string) float64 {
	shared := 0
	for _, token := range b {
		if a[token] {
			shared++
		}
	}
	if shared == 0 {
		return 0
	}
	return float64(2*shared) / float64(len(a)+len(b))
}
