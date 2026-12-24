package receipts

import (
	"regexp"
	"slices"
	"strconv"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/cockroachdb/apd/v3"

	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/textx"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

const (
	merchantMax = 80
	amountMax   = 24
)

var highest = apd.New(1, 12) // 超過 1 兆幾乎都是辨識雜訊

// Draft 是預填到表單的欄位，看不出來的都是 null。對應 ReceiptOcrDraft。
type Draft struct {
	Amount   *float64 `json:"amount"`
	Currency *string  `json:"currency"`
	Date     *string  `json:"date"`
	Merchant *string  `json:"merchant"`
}

// raw 是供應商的回覆。fields 裡沒有的欄位代表供應商沒有提供，和提供 null 不同。
type raw struct {
	text   string
	fields map[string]any
}

// 前面的標籤優先，所以最後應付的金額排在小計前面。
var (
	amountLabels   = labels("應付", "實付", "總計", "合計", "總額", "total due", "amount due", "total", "amount", "小計", "subtotal")
	dateLabels     = labels("日期", "交易時間", "時間", "date")
	merchantLabels = labels("店家", "商店", "店名", "商家", "merchant", "store")
	currencyCodes  = []string{"TWD", "USD", "JPY", "EUR", "CNY", "HKD"}
)

// label 的 re 只有英文標籤才有，前後不能是英文字母，Subtotal 才不會當成 Total。
type label struct {
	text string
	re   *regexp.Regexp
}

func labels(names ...string) []label {
	out := make([]label, len(names))
	for i, name := range names {
		out[i].text = name
		if name[0] < 'a' || name[0] > 'z' {
			continue
		}
		// 不用 (?i)，它會把 ſ 也當成 s，JavaScript 沒有 u 旗標時不會。
		var b strings.Builder
		for _, r := range name {
			if r == ' ' {
				b.WriteString(ws + "+")
			} else {
				b.WriteString("[" + string(r) + strings.ToUpper(string(r)) + "]")
			}
		}
		out[i].re = regexp.MustCompile(`(?:^|[^A-Za-z])(` + b.String() + `)(?:$|[^A-Za-z])`)
	}
	return out
}

// find 回傳標籤在這一行的位置，沒有時是 -1。
func (l label) find(line string) int {
	if l.re == nil {
		return strings.Index(line, l.text)
	}
	if m := l.re.FindStringSubmatchIndex(line); m != nil {
		return m[2]
	}
	return -1
}

const ws = `[\t\n\v\f\r \x{a0}\x{1680}\x{2000}-\x{200a}\x{2028}\x{2029}\x{202f}\x{205f}\x{3000}\x{feff}]`

var (
	spaces    = regexp.MustCompile(ws + `+`)
	newline   = regexp.MustCompile(`\r?\n`)
	separator = regexp.MustCompile(`^(?:` + ws + `|[:：=])+`)

	amountShape = regexp.MustCompile(`^[^\d+-]{0,4}(-?\d[\d,]*(?:\.\d{1,3})?)[^\d]{0,4}$`)
	grouped     = regexp.MustCompile(`^-?\d{1,3}(,\d{3})+$`)
	candidates  = regexp.MustCompile(`\d{1,3}(?:,\d{3})+(?:\.\d{1,2})?|\d+(?:\.\d{1,3})?`)

	isoDate    = regexp.MustCompile(`(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})`)
	compact    = regexp.MustCompile(`(?:^|\D)(\d{4})(\d{2})(\d{2})(?:\D|$)`)
	compactROC = regexp.MustCompile(`(?:^|\D)(1\d{2})(\d{2})(\d{2})(?:\D|$)`)
	rocDate    = regexp.MustCompile(`(?:^|\D)(\d{3})[-/.](\d{1,2})[-/.](\d{1,2})(?:\D|$)`)

	// 找金額之前先拿掉日期與時間，2026-10-07 的年份才不會當成金額。
	dateLike = []*regexp.Regexp{
		regexp.MustCompile(`\d{4}[-/.]\d{1,2}[-/.]\d{1,2}`), regexp.MustCompile(`\b\d{3}[-/.]\d{1,2}[-/.]\d{1,2}\b`),
		regexp.MustCompile(`\b\d{8}\b`), regexp.MustCompile(`\d{1,2}:\d{2}(?::\d{2})?`),
	}
	rocToken = regexp.MustCompile(`\b1\d{2}(?:0[1-9]|1[0-2])(?:0[1-9]|[12]\d|3[01])\b`)

	numbersOnly = regexp.MustCompile(`^(?:` + ws + `|[\d.,:/\\-])+$`)
	twoLetters  = regexp.MustCompile(`\p{L}{2,}`)
	anyDigit    = regexp.MustCompile(`\d`)
)

// clean 對應 clampText：連續空白變成一格，再截到 most 個字。
func clean(v any, most int) string {
	if v == nil {
		return ""
	}
	return textx.Slice(textx.Trim(spaces.ReplaceAllLiteralString(jsin.Text(v), " ")), most)
}

// amountOf 對應 normalizeReceiptAmount，看不懂時回傳 nil。
func amountOf(v any) *apd.Decimal {
	if v == nil {
		return nil
	}
	text := textx.Trim(jsin.Text(v))
	if text == "" || textx.Len(text) > amountMax {
		return nil
	}
	m := amountShape.FindStringSubmatch(units(text))
	if m == nil {
		return nil
	}
	if whole, _, _ := strings.Cut(m[1], "."); strings.Contains(whole, ",") && !grouped.MatchString(whole) {
		return nil // 1,23 這種寫法不是千分位
	}
	n, err := money.ParseDecimal(strings.ReplaceAll(m[1], ",", ""))
	if err != nil || n.Sign() <= 0 || n.Cmp(highest) > 0 {
		return nil
	}
	n, err = money.RoundPlaces(n, 2)
	if err != nil {
		return nil
	}
	return n
}

// units 把超出基本平面的字元換成兩個字元。這個比對不看字元內容，只看有幾個 JavaScript 字元。
func units(s string) string {
	var b strings.Builder
	for _, r := range s {
		if r > 0xffff {
			b.WriteString("\ue000\ue000")
		} else {
			b.WriteRune(r)
		}
	}
	return b.String()
}

// dateOf 對應 normalizeReceiptDate。相對日期以使用者的時區換算，不存在的日期回傳空字串。
func dateOf(v any, now time.Time, timezone string) (string, error) {
	text := clean(v, 40)
	for days, words := range [][]string{{"昨天", "昨日"}, {"今天", "今日"}} {
		if slices.ContainsFunc(words, func(w string) bool { return strings.Contains(text, w) }) {
			today, err := usertime.Today(now, timezone)
			if err != nil {
				return "", err
			}
			date, _ := usertime.AddDays(today, days-1)
			return date, nil
		}
	}
	for _, c := range []struct {
		re     *regexp.Regexp
		offset int // 民國年加上 1911
	}{{isoDate, 0}, {compact, 0}, {compactROC, 1911}, {rocDate, 1911}} {
		if m := c.re.FindStringSubmatch(text); m != nil {
			n := func(i int) int { v, _ := strconv.Atoi(m[i]); return v } // 都是一到四位數字
			if n(1) == 0 {
				return "", nil // 沒有民國 0 年
			}
			return calendar(n(1)+c.offset, n(2), n(3)), nil
		}
	}
	return "", nil
}

func calendar(year, month, day int) string {
	date := time.Date(year, time.Month(month), day, 0, 0, 0, 0, time.UTC)
	if year < 1900 || year > 2999 || int(date.Month()) != month || date.Day() != day {
		return ""
	}
	return date.Format(time.DateOnly)
}

// currencyOf 對應 normalizeReceiptCurrency。
func currencyOf(v any) string {
	if v == nil {
		return ""
	}
	text := textx.Upper(jsin.Text(v))
	letter := func(i int) bool { return i >= 0 && i < len(text) && text[i] >= 'A' && text[i] <= 'Z' }
	for _, code := range currencyCodes {
		for at := 0; ; at++ {
			i := strings.Index(text[at:], code)
			if i < 0 {
				break
			}
			if at += i; !letter(at-1) && !letter(at+len(code)) {
				return code
			}
		}
	}
	switch {
	case strings.Contains(text, "NT$") || strings.Contains(text, "$NT"):
		return "TWD"
	case strings.ContainsAny(text, "¥円") || strings.Contains(text, "JPY"):
		return "JPY"
	case strings.Contains(text, "$") || strings.Contains(text, "USD"):
		return "USD"
	}
	return ""
}

// merchantOf 對應 normalizeReceiptMerchant，太短或只有數字的不是店名。
func merchantOf(v any) string {
	text := clean(v, merchantMax)
	if textx.Len(text) < 2 || numbersOnly.MatchString(text) {
		return ""
	}
	return text
}

// after 對應 lineValue：依標籤的優先順序，找第一個後面有內容的行。沒有時 ok 是 false。
func after(text string, list []label) (value string, ok bool) {
	lines := newline.Split(text, -1)
	for _, l := range list {
		for _, line := range lines {
			at := l.find(line)
			if at < 0 {
				continue
			}
			tail := line[at:]
			for range textx.Len(l.text) { // 和 Node 一樣跳過標籤的字數，標籤中間有好幾個空白時會少跳
				_, size := utf8.DecodeRuneInString(tail)
				tail = tail[size:]
			}
			if tail = textx.Trim(separator.ReplaceAllLiteralString(tail, "")); tail != "" {
				return tail, true
			}
		}
	}
	return "", false
}

func stripDates(text string) string {
	for _, re := range dateLike {
		text = re.ReplaceAllLiteralString(text, " ")
	}
	return text
}

// largest 對應 allAmountCandidates，沒有標籤時取最大的數字。
func largest(text string) *apd.Decimal {
	lines := newline.Split(text, -1)
	for i, line := range lines {
		// 有日期標籤的那一行才把 1130102 當成民國日期，否則可能真的是金額。
		if slices.ContainsFunc(dateLabels, func(l label) bool { return l.find(line) >= 0 }) {
			lines[i] = rocToken.ReplaceAllLiteralString(line, " ")
		}
	}
	var best *apd.Decimal
	for _, text := range candidates.FindAllString(stripDates(strings.Join(lines, "\n")), -1) {
		if n := amountOf(text); n != nil && (best == nil || n.Cmp(best) > 0) {
			best = n
		}
	}
	return best
}

// guessMerchant 對應 guessMerchantFromText：第一個沒有數字、又有連續兩個字母以上的行。
func guessMerchant(text string) string {
	for _, line := range newline.Split(stripDates(text), -1) {
		line = textx.Trim(spaces.ReplaceAllLiteralString(line, " "))
		if n := textx.Len(line); n >= 2 && n <= merchantMax && !anyDigit.MatchString(line) && twoLetters.MatchString(line) {
			return line
		}
	}
	return ""
}

func filled(s string) *string {
	if s == "" {
		return nil
	}
	return &s
}

// parse 對應 parseReceiptOcrResult。供應商給的欄位優先，沒有給的才從文字推測。
func parse(in raw, now time.Time, timezone string) (Draft, []string, error) {
	var d Draft
	warnings := []string{}
	labelled, hasLabel := after(in.text, amountLabels)
	amount, sent := in.fields["amount"]
	var n *apd.Decimal
	switch {
	case sent:
		n = amountOf(amount)
	case hasLabel:
		n = amountOf(labelled)
	default:
		n = largest(in.text)
	}
	if n != nil {
		value, err := n.Float64()
		if err != nil {
			return d, nil, err
		}
		d.Amount = &value
	} else if sent || hasLabel {
		warnings = append(warnings, "amount_invalid")
	} else if textx.Trim(in.text) != "" {
		warnings = append(warnings, "amount_not_found")
	}

	currency, sent := in.fields["currency"]
	if !sent {
		currency = labelled + " " + in.text
	}
	d.Currency = filled(currencyOf(currency))

	date, sent := in.fields["date"]
	if !sent {
		if text, ok := after(in.text, dateLabels); ok {
			date = text
		} else {
			date = rocToken.ReplaceAllLiteralString(in.text, " ")
		}
	}
	resolved, err := dateOf(date, now, timezone)
	if err != nil {
		return d, nil, err
	}
	if d.Date = filled(resolved); d.Date == nil && sent {
		warnings = append(warnings, "date_invalid")
	}

	merchant := merchantOf(in.fields["merchant"])
	if merchant == "" {
		if text, ok := after(in.text, merchantLabels); ok {
			merchant = merchantOf(text)
		}
	}
	if merchant == "" {
		merchant = merchantOf(guessMerchant(in.text))
	}
	d.Merchant = filled(merchant)
	return d, warnings, nil
}
