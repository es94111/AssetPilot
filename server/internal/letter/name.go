package letter

import (
	"regexp"
	"strings"
	"unicode"

	"github.com/es94111/AssetPilot/server/internal/textx"
)

// 名稱在信裡最多幾個字（和 textx.Len 相同的算法）。
//
// 帳本名稱可以有 80 個字，夠放一整句廣告，所以主旨與大標題只放邀請者的名稱，帳本名稱只出現在內文的一列。
const (
	PersonMax = 20
	LedgerMax = 40
)

const joiner = '\u200d' // 家庭等合成的 emoji 要靠它

// 網址與信箱的句點後面一定接著字母，小數的後面是數字。
var linkDot = regexp.MustCompile(`\.(\pL)`)

// Name 整理使用者取的名稱，讓它在別人收到的信裡只能是名稱：
//
//   - 只有一行，也沒有看不見的字元與左右相反的控制字元。
//   - 裡面的網址不會變成可以點的連結。信箱會自動把 evil.com 變成連結，換成全形句點就不會。
//   - 不超過 max 個字。
//
// 這裡不擋字詞。Slack 用字詞規則擋邀請信時，被擋的有七成其實是正常的邀請。
func Name(s string, max int) string {
	s = strings.Map(func(r rune) rune {
		if r != joiner && (unicode.Is(unicode.Cf, r) || unicode.Is(unicode.Co, r) || unicode.IsControl(r) && !unicode.IsSpace(r)) {
			return -1
		}
		return r
	}, s)
	s = strings.Join(strings.Fields(s), " ")
	s = strings.ReplaceAll(linkDot.ReplaceAllString(s, "．$1"), "://", "：//")
	if textx.Len(s) > max {
		s = strings.TrimRightFunc(textx.Slice(s, max-1), func(r rune) bool { return r == joiner || unicode.IsSpace(r) }) + "…"
	}
	return s
}
