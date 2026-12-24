package notices

import (
	"encoding/json"
	"errors"
	"fmt"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"unicode/utf8"

	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/textx"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// Draft 是辨識出來、等使用者確認的欄位，沒有把握的都是 null。對應 NotificationDraftFields。
type Draft struct {
	Amount     *string `json:"amount"`
	Currency   *string `json:"currency"`
	Merchant   *string `json:"merchant"`
	OccurredAt *string `json:"occurredAt"`
	Date       *string `json:"date"`
}

// Recognition 是辨識結果。Outcome 是 ignored、draft 或 needs_review，ignored 沒有草稿。
type Recognition struct {
	Outcome string `json:"outcome"`
	Draft   *Draft `json:"draft,omitzero"`
}

// finder 找出文字裡所有的位置。
type finder interface{ all(s string) [][]int }

type plain struct{ *regexp.Regexp }

func (p plain) all(s string) [][]int {
	found := p.FindAllStringIndex(s, -1)
	for i, m := range found {
		found[i] = []int{m[0], m[1], m[0], m[1]} // 和 guarded 一樣，第 1 組是比對結果
	}
	return found
}

func words(pattern string) finder { return plain{regexp.MustCompile("(?i)" + pattern)} }

// wholeWord 的前一個字元不能是英文字母，XA$ 才不會當成澳幣。after 是後面的條件。
func wholeWord(pattern, after string) finder {
	return guarded{letter, regexp.MustCompile("(?i)(" + pattern + ")" + after)}
}

const noLetter = `(?:[^A-Z]|$)`

var (
	currencyNames = map[string][]finder{
		"TWD": {words(`NT` + ws + `*\$|新?[台臺]幣`)},
		"USD": {words(`US` + ws + `*\$|美元|美金`)},
		"JPY": {words(`JP` + ws + `*¥|日[元圓幣]`)},
		"CNY": {words(`人民幣`), wholeWord(`RMB`, noLetter)},
		"HKD": {words(`HK` + ws + `*\$|港[幣元]`)},
		"KRW": {words(`韓[元圜幣]|₩`)},
		"EUR": {words(`歐[元圓]|€`)},
		"GBP": {words(`英鎊|£`)},
		"AUD": {words(`澳幣|澳元`), wholeWord(`AU?`+ws+`*\$`, "")},
		"CAD": {words(`加幣|加元`), wholeWord(`CA?`+ws+`*\$`, "")},
		"SGD": {words(`新加坡[幣元]`), wholeWord(`SG?`+ws+`*\$`, "")},
	}
	currencyCode = wholeWord(`[A-Z]{3}`, noLetter)
	amountLabel  = []finder{words(`[$¥€£₩]|金額|\bamount\b`), guarded{re: regexp.MustCompile(`(元)(?:[^\x{4e00}-\x{9fff}]|$)`)}}
	moneyAmount  = guarded{func(r rune) bool { return digit(r) || r == '.' || r == ',' },
		regexp.MustCompile(`(\d{1,3}(?:,\d{3})+(?:\.\d{1,2})?|\d{1,9}(?:\.\d{1,2})?)(?:[^\d.,]|$)`)}

	convertedLabel = regexp.MustCompile(`(?i)折合|換算(?:為|成)?|約合|\bequivalent(?: to)?\b|\bconverted(?: to| amount)?\b`)
	originalLabel  = regexp.MustCompile(`(?i)原幣(?:別|金額)?|\boriginal (?:amount|currency)\b`)
	otherLabel     = regexp.MustCompile(`(?i)餘額|可用(?:信用)?額度|手續費|回饋點數|\b(?:balance|available credit|(?:service |transaction )?fee|reward points)\b`)
	plainAmount    = regexp.MustCompile(`^\d{1,9}(?:\.\d{1,2})?$`)
)

// upTo 對應 s.split(re, 1)[0]。
func upTo(s string, re *regexp.Regexp) string {
	if m := re.FindStringIndex(s); m != nil {
		return s[:m[0]]
	}
	return s
}

// originalMoney 對應 originalMoneyEvidence，拿掉換算後的金額、餘額、手續費與點數。
func originalMoney(text string) string {
	if m := originalLabel.FindStringIndex(text); m != nil {
		text = text[m[1]:]
	}
	text = upTo(text, convertedLabel)
	var out []string
	start := 0
	for i, r := range text {
		next := text[i+utf8.RuneLen(r):]
		if strings.ContainsRune("，。；;、\n", r) || r == ',' && (next == "" || !digit(rune(next[0]))) {
			out, start = append(out, upTo(text[start:i], otherLabel)), len(text)-len(next)
		}
	}
	return strings.Join(append(out, upTo(text[start:], otherLabel)), "\n")
}

// amountText 對應 amountString，去掉多餘的 0，不合格時是空字串。
func amountText(v any) string {
	s, _ := v.(string)
	if s = textx.Trim(s); !plainAmount.MatchString(s) {
		return ""
	}
	n, err := strconv.ParseFloat(s, 64)
	if err != nil || n <= 0 {
		return ""
	}
	return strconv.FormatFloat(n, 'f', -1, 64)
}

// marker 是幣別或金額字樣的位置，currency 是空字串時只知道旁邊是金額。
type marker struct {
	start, end int
	currency   string
}

func moneyMarkers(text string) []marker {
	var out []marker
	add := func(currency string, finders ...finder) {
		for _, f := range finders {
			for _, m := range f.all(text) {
				out = append(out, marker{m[2], m[3], currency})
			}
		}
	}
	for currency, names := range currencyNames {
		add(currency, names...)
	}
	for _, m := range currencyCode.all(text) {
		if code := strings.ToUpper(text[m[2]:m[3]]); money.ValidCurrency(code) {
			out = append(out, marker{m[2], m[3], code})
		}
	}
	add("", amountLabel...)
	return out
}

// checkMoney 對應 validatedMoney。模型只提供要比對的值，金額旁邊一定要有幣別或金額字樣才採用。
func checkMoney(rawAmount, rawCurrency any, text string) (amount, currency *string) {
	text = originalMoney(text)
	markers := moneyMarkers(text)
	wanted := amountText(rawAmount)
	if wanted != "" {
		ends, starts := map[int]bool{}, map[int]bool{}
		for _, m := range moneyAmount.all(text) {
			if amountText(strings.ReplaceAll(text[m[2]:m[3]], ",", "")) != wanted {
				continue
			}
			label := strings.TrimRightFunc(text[:m[2]], textx.IsSpace)
			if r, size := utf8.DecodeLastRuneInString(label); r == ':' || r == '：' {
				label = label[:len(label)-size]
			}
			ends[len(strings.TrimRightFunc(label, textx.IsSpace))] = true
			starts[len(text)-len(strings.TrimLeftFunc(text[m[3]:], textx.IsSpace))] = true
		}
		markers = slices.DeleteFunc(markers, func(m marker) bool { return !ends[m.end] && !starts[m.start] })
		if len(markers) > 0 {
			amount = &wanted
		}
	}
	if code, ok := rawCurrency.(string); ok && money.ValidCurrency(code) {
		code = strings.ToUpper(code)
		if slices.ContainsFunc(markers, func(m marker) bool { return m.currency == code }) {
			currency = &code
		}
	}
	return amount, currency
}

var (
	clockText = regexp.MustCompile(`(?:^|\D)(\d{1,2}):([0-5]\d)(?:\D|$)`)
	dayText   = guarded{digit, regexp.MustCompile(`((?:(\d{4})[年./-])?(\d{1,2})[月./-](\d{1,2}))(?:\D|$)`)}
)

// checkTime 對應 validatedDate。模型給的時間要和通知裡寫的日期、時分相同，才採用。
func checkTime(value, rawEvidence any, n Notice, timezone string) (occurredAt, date *string, err error) {
	text, _ := value.(string)
	at, ok := instant(text)
	received, _ := instant(n.ReceivedAt)
	if !ok || at.Sub(received).Abs() > retention {
		return nil, nil, nil
	}
	evidence, _ := rawEvidence.(string)
	evidence = textx.NFKC(textx.Trim(evidence))
	if textx.Len(evidence) > 80 || !strings.Contains(n.text(), evidence) {
		return nil, nil, nil
	}
	clock, days := clockText.FindStringSubmatch(evidence), dayText.all(evidence)
	if clock == nil || len(days) == 0 {
		return nil, nil, nil
	}
	p, err := usertime.Parts(at, timezone)
	if err != nil {
		return nil, nil, err
	}
	number := func(s string) int { v, _ := strconv.Atoi(s); return v } // 都是一到四位數字
	part := func(i int) int { return number(evidence[days[0][2*i]:days[0][2*i+1]]) }
	if p.Hour != number(clock[1]) || p.Minute != number(clock[2]) || p.Month != part(3) || p.Day != part(4) || days[0][4] >= 0 && p.Year != part(2) {
		return nil, nil, nil
	}
	return new(usertime.ISO(at)), new(fmt.Sprintf("%d-%02d-%02d", p.Year, p.Month, p.Day)), nil
}

var (
	errCompletion = errors.New("invalid_completion")
	fence         = regexp.MustCompile("(?i)^```(?:json)?" + ws + `*([\s\S]*?)` + ws + "*```$")
)

// parseCompletion 對應 parseNotificationCompletion，payload 是辨識服務回傳的 JSON。
func parseCompletion(payload any, n Notice, timezone string) (Recognition, error) {
	root, _ := payload.(map[string]any)
	choices, _ := root["choices"].([]any)
	if len(choices) == 0 {
		return Recognition{}, errCompletion
	}
	choice, _ := choices[0].(map[string]any)
	reply, _ := choice["message"].(map[string]any)
	content, ok := reply["content"].(string)
	if !ok || textx.Len(content) > 8192 {
		return Recognition{}, errCompletion
	}
	content = textx.Trim(content)
	if m := fence.FindStringSubmatch(content); m != nil {
		content = m[1]
	}
	var fields map[string]any
	if json.Unmarshal([]byte(content), &fields) != nil || fields == nil {
		return Recognition{}, errCompletion
	}
	kind := fields["kind"]
	if kind == "non_purchase" {
		return Recognition{Outcome: "ignored"}, nil
	}
	if kind != "purchase" && kind != "unknown" {
		return Recognition{}, errCompletion
	}
	var d Draft
	var err error
	text := n.text()
	d.Amount, d.Currency = checkMoney(fields["amount"], fields["currency"], text)
	merchant, _ := fields["merchant"].(string)
	merchant = textx.NFKC(textx.Trim(merchant))
	// 店名必須原封不動出現在通知裡，而且不是帳號這類識別資料。
	if merchant != "" && textx.Len(merchant) <= 100 && strings.Contains(text, merchant) &&
		redact(merchant) == merchant && !strings.Contains(merchant, "\n") && !strings.Contains(merchant, "[識別") {
		d.Merchant = &merchant
	}
	if d.OccurredAt, d.Date, err = checkTime(fields["occurredAt"], fields["timeEvidence"], n, timezone); err != nil {
		return Recognition{}, err
	}
	out := Recognition{Outcome: "needs_review", Draft: &d}
	if kind == "purchase" && d.Amount != nil && d.Currency != nil && d.Merchant != nil && d.OccurredAt != nil {
		out.Outcome = "draft"
	}
	return out, nil
}
