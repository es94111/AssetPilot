package letter

import (
	"regexp"
	"strings"
	"unicode"

	"golang.org/x/text/unicode/norm"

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

// blanks 看起來是空白，卻不算空白字元。名稱只有它們時，主旨會變成沒有名字。
const blanks = "\u115f\u1160\u3164\uffa0\u2800"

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
		if strings.ContainsRune(blanks, r) {
			return ' '
		}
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

// phoneDigits 是名稱裡有幾個數字就當成電話。市話加區碼最少 8 碼，中間可能換成別的字。
const phoneDigits = 7

// alike 把長得像的字換成同一個，只列最常拿來冒充的。
var alike = strings.NewReplacer(
	"i", "l", "1", "l", "|", "l", "!", "l", "ł", "l", "0", "o", "$", "s", "@", "a",
	"а", "a", "е", "e", "о", "o", "р", "p", "с", "c", "ѕ", "s", "т", "t", "і", "l", "ӏ", "l", // 斯拉夫字母
	"α", "a", "ε", "e", "ο", "o", "ρ", "p", "τ", "t", "ι", "l", // 希臘字母
)

// plain 只留下字母與數字，全形、大小寫、重音、分隔的符號與長得像的字都不算。符號也有長得像的，要先換再刪。
func plain(s string) string {
	return strings.Map(func(r rune) rune {
		if unicode.IsLetter(r) || unicode.IsNumber(r) {
			return r
		}
		return -1
	}, alike.Replace(strings.ToLower(norm.NFKD.String(s))))
}

var official = func() (words []string) {
	for _, word := range []string{"assetpilot", "官方", "官網", "官网", "客服", "專線", "管理員", "管理员", "系統", "系统", "安全中心", "official", "support"} {
		words = append(words, plain(word))
	}
	return words
}()

// Personal 判斷整理過的名稱能不能寫進信裡，人和帳本的名稱都用。
//
// 名稱是自己取的，會出現在我們寄的信裡，所以像我們寄的、像客服、夾帶電話、或看不見的都不採用，人改用信箱稱呼，
// 帳本寫「共用帳本」。只是換個稱呼，邀請照樣寄得出去，所以寧可多擋。長得像的字擋不完，標題下面仍然一定要寫出信箱。
func Personal(name string) bool {
	visible := strings.ContainsFunc(name, func(r rune) bool { return unicode.In(r, unicode.L, unicode.N, unicode.P, unicode.S) })
	digits := 0
	for _, r := range norm.NFKD.String(name) {
		if unicode.IsDigit(r) {
			digits++
		}
	}
	if !visible || digits >= phoneDigits {
		return false
	}
	text := plain(name)
	for _, word := range official {
		if strings.Contains(text, word) {
			return false
		}
	}
	return true
}
