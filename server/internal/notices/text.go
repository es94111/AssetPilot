package notices

import (
	"regexp"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/es94111/AssetPilot/server/internal/textx"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

const (
	retention   = 7 * 24 * time.Hour // 超過這麼久的通知不再辨識
	futureSlack = 5 * time.Minute    // 容許手機時鐘快一點
	maxTitle    = 240
	maxBody     = 4000
)

// JavaScript 的 \s，Go 的 \s 只有 ASCII 空白。
const (
	ws  = `[\t\n\v\f\r \x{a0}\x{1680}\x{2000}-\x{200a}\x{2028}\x{2029}\x{202f}\x{205f}\x{3000}\x{feff}]`
	nws = `[^\t\n\v\f\r \x{a0}\x{1680}\x{2000}-\x{200a}\x{2028}\x{2029}\x{202f}\x{205f}\x{3000}\x{feff}]`
)

// guarded 對應前後有條件的 JavaScript 正規表示式。Go 的 regexp 沒有 (?<!…) 與 (?!…)。
//
// before 是 (?<!…)：前一個字元符合時，這個位置不算。re 的第 1 組是比對結果，而且從它開始。
// (?!…) 寫成第 1 組後面接「不在清單裡的字元或結尾」，挑選的順序和 JavaScript 回溯的結果相同。
// 每次從字串中間找起，所以 re 不可以有 ^ 和 \b。
type guarded struct {
	before func(rune) bool
	re     *regexp.Regexp
}

// all 對應帶有 g 的 matchAll，回傳各組在 s 的位置。
func (g guarded) all(s string) [][]int {
	var out [][]int
	for at := 0; ; {
		m := g.re.FindStringSubmatchIndex(s[at:])
		if m == nil {
			return out
		}
		for i := range m {
			if m[i] >= 0 {
				m[i] += at
			}
		}
		if previous, size := utf8.DecodeLastRuneInString(s[:m[2]]); size > 0 && g.before != nil && g.before(previous) {
			_, size = utf8.DecodeRuneInString(s[m[2]:])
			at = m[2] + size
			continue
		}
		out = append(out, m)
		at = m[3] // 從第 1 組的結尾繼續，後面用來判斷的字元還可以再用
	}
}

func (g guarded) replace(s, with string) string {
	var b strings.Builder
	last := 0
	for _, m := range g.all(s) {
		b.WriteString(s[last:m[2]])
		b.WriteString(with)
		last = m[3]
	}
	return b.String() + s[last:]
}

func digit(r rune) bool  { return '0' <= r && r <= '9' }
func letter(r rune) bool { return 'a' <= r && r <= 'z' || 'A' <= r && r <= 'Z' }

var (
	links    = regexp.MustCompile(`(?i)https?://` + nws + `+`)
	mailbox  = regexp.MustCompile(`(?i)[\w.%+-]+@[\w.-]+\.[a-z]{2,}`)
	national = regexp.MustCompile(`(?i)\b[A-Z][12]\d{8}\b`)
	controls = regexp.MustCompile(`[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]`)

	masked = guarded{func(r rune) bool { return letter(r) || digit(r) || strings.ContainsRune("*•×", r) },
		regexp.MustCompile(`(?i)((?:\d{2,6}[ \t-]*)?(?:[*x•×][ \t-]*){2,18}\d{2,6})(?:\D|$)`)}
	labelled = guarded{re: regexp.MustCompile(`(?i)((?:卡號|卡片|信用卡|金融卡|簽帳卡|帳號|帳戶|賬號|card(?: number)?|account(?: number)?)` +
		`(?:` + ws + `*(?:末[四4]碼|末碼|尾號|ending in|last four))?` + ws + `*[:：#]?` + ws + `*[(【\[]?` + ws + `*\d(?:[ \t-]?\d){3,18})(?:[^\d.]|$)`)}
	lastFour   = guarded{re: regexp.MustCompile(`(?i)((?:末[四4]碼|尾號|ending in)` + ws + `*[:：]?` + ws + `*\d{4})(?:\D|$)`)}
	longNumber = guarded{digit, regexp.MustCompile(`((?:\d[ \t-]?){11,18}\d)(?:\D|$)`)}
	mobile     = guarded{digit, regexp.MustCompile(`(09\d{2}[ \t-]?\d{3}[ \t-]?\d{3})(?:\D|$)`)}
)

// redact 對應 redactNotificationText。iOS 在排入佇列前已經遮過一次，
// 伺服器再做一次，持有有效憑證的呼叫端才無法把原始帳號送出去。
func redact(s string) string {
	const hidden = "[識別資料已遮蔽]"
	s = links.ReplaceAllLiteralString(textx.NFKC(s), "[連結已遮蔽]")
	s = mailbox.ReplaceAllLiteralString(s, "[信箱已遮蔽]")
	s = labelled.replace(masked.replace(s, hidden), hidden)
	s = longNumber.replace(lastFour.replace(s, "[末碼已遮蔽]"), hidden)
	s = mobile.replace(national.ReplaceAllLiteralString(s, hidden), "[電話已遮蔽]")
	return textx.Trim(controls.ReplaceAllLiteralString(s, " "))
}

var (
	nonPurchase = regexp.MustCompile(`(?i)\b(?:OTP|one[- ]time (?:code|password)|verification code|login alert|payment (?:failed|declined)|refund(?:ed)?|cash withdrawal|funds transfer|statement reminder)\b` +
		`|(?:一次性|動態|簡訊|授權|交易|消費|刷卡)驗證碼|驗證碼` + ws + `*[:：]?` + ws + `*\d|您的驗證碼|登入(?:成功|通知|提醒|異常|驗證)|優惠活動|限時優惠|抽獎` +
		`|付款失敗|交易失敗|消費失敗|交易拒絕|刷卡失敗|授權失敗|授權未成功|退(?:款|刷|貨)(?:成功|完成|通知|金額|[:：])|(?:完成|已)退(?:款|刷|貨)` +
		`|轉帳(?:成功|完成|通知|金額|[:：])|(?:完成|已)轉帳|扣繳|繳款(?:成功|完成|期限|提醒)|帳單(?:提醒|已出帳)|存款(?:通知|成功)|提款(?:通知|成功)`)
	purchaseClue       = regexp.MustCompile(`(?i)消費|刷卡|交易|付款|支付|扣款|授權|\b(?:purchase|paid|payment|transaction|card spend|debited)\b`)
	authenticationCode = regexp.MustCompile(`(?i)(?:驗證碼|認證碼|安全碼|動態密碼)` + ws + `*(?:為|是|[:：=])?` + ws + `*[(【\[]?` + ws + `*\d(?:[ \t-]?\d){2,11}` +
		`|\b(?:CVV|CVC|security code|authentication code|passcode)\b`)
)

// Notice 是遮蔽過、可以送去辨識的通知，對應 NotificationInput。
type Notice struct {
	SourceID   string `json:"sourceId"`
	Title      string `json:"title"`
	Subtitle   string `json:"subtitle"`
	Body       string `json:"body"`
	ReceivedAt string `json:"receivedAt"`
}

func (n Notice) text() string { return n.Title + "\n" + n.Subtitle + "\n" + n.Body }

var isoText = regexp.MustCompile(`^\d{4}-\d{2}-\d{2}T(?:[01]\d|2[0-3]):[0-5]\d:[0-5]\d(?:\.\d{1,3})?(?:Z|[+-](?:[01]\d|2[0-3]):[0-5]\d)$`)

// instant 對應 isoMillis，一定要寫明時區。
func instant(s string) (time.Time, bool) {
	if !isoText.MatchString(s) || !usertime.ValidDate(s[:10]) {
		return time.Time{}, false
	}
	at, err := time.Parse(time.RFC3339, s)
	return at, err == nil
}

// optionalText 讀取可以省略的文字，null 不算省略。
func optionalText(fields map[string]any, key string, limit int) (string, bool) {
	v, sent := fields[key]
	s, ok := v.(string)
	return s, !sent || ok && textx.Len(s) <= limit
}

// prepare 對應 prepareNotificationInput。status 是 invalid、ignored 或 ok，不是消費的通知不會送出去。
func prepare(value any, now time.Time) (status string, notice Notice) {
	fields, _ := value.(map[string]any)
	sourceID, _ := fields["sourceId"].(string)
	title, titleOK := optionalText(fields, "title", maxTitle)
	subtitle, subtitleOK := optionalText(fields, "subtitle", maxTitle)
	body, bodyOK := optionalText(fields, "body", maxBody)
	received, _ := fields["receivedAt"].(string)
	at, valid := instant(received)
	if !knownSource(sourceID) || !titleOK || !subtitleOK || !bodyOK || !valid || at.Before(now.Add(-retention)) || at.After(now.Add(futureSlack)) {
		return "invalid", Notice{}
	}
	text := textx.NFKC(title + "\n" + subtitle + "\n" + body)
	if nonPurchase.MatchString(text) || authenticationCode.MatchString(text) || !purchaseClue.MatchString(text) {
		return "ignored", Notice{}
	}
	return "ok", Notice{
		SourceID: sourceID, Title: textx.Slice(redact(title), maxTitle), Subtitle: textx.Slice(redact(subtitle), maxTitle),
		Body: textx.Slice(redact(body), maxBody), ReceivedAt: usertime.ISO(at),
	}
}
