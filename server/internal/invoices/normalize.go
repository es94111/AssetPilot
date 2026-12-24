package invoices

import (
	"net/http"
	"regexp"
	"strconv"
	"strings"
	"time"

	"github.com/cockroachdb/apd/v3"

	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/textx"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

const (
	maxInvoices     = 10_000
	maxPages        = 500
	maxItems        = 1_000
	maxIssuedLength = 60
)

// providerItem 與 providerInvoice 對應 InvosInvoiceItem、InvosInvoice。金額是去掉尾端 0 的十進位文字。
type providerItem struct {
	Name             string  `json:"name"`
	Quantity         *string `json:"quantity"`
	UnitPrice        *string `json:"unitPrice"`
	Subtotal         string  `json:"subtotal"`
	AdjustedSubtotal string  `json:"adjustedSubtotal"`
}

type providerInvoice struct {
	InvoiceNumber        string         `json:"invoiceNumber"`
	IssueDate            string         `json:"issueDate"`
	IssuedAt             string         `json:"issuedAt"`
	SellerName           string         `json:"sellerName"`
	SellerID             string         `json:"sellerId"`
	InvoiceTotal         int64          `json:"invoiceTotal"`
	DetailsDiscountTotal string         `json:"detailsDiscountTotal"`
	Items                []providerItem `json:"items"`
}

type providerPage struct {
	invoices               []providerInvoice
	raw, pages, totalCount int
}

func formatError() error {
	return Error(http.StatusBadGateway, "InvoiceProviderFormat", "發票存摺回傳的資料格式無法辨識，請稍後重試")
}

// object 不是 JSON 物件時回傳 nil，讀取任何欄位都得到 nil。
func object(v any) map[string]any {
	m, _ := v.(map[string]any)
	return m
}

// first 對應 row.a ?? row.b ?? row.c。
func first(row map[string]any, keys ...string) any {
	for _, key := range keys {
		if v := row[key]; v != nil {
			return v
		}
	}
	return nil
}

// asText 對應 String(value)，只接受文字與數字。
func asText(v any) (string, bool) {
	switch x := v.(type) {
	case string:
		return x, true
	case float64:
		if x == 0 {
			return "0", true
		}
		return jsin.String(x), true
	}
	return "", false
}

func textOf(v any, limit int) string {
	s, _ := asText(v)
	return textx.Slice(textx.Trim(s), limit)
}

var moneyText = regexp.MustCompile(`^-?\d{1,16}(\.\d{1,8})?$`)

// moneyOf 對應 money，看不懂或超過安全整數時回傳 nil。
func moneyOf(v any) *apd.Decimal {
	raw, ok := asText(v)
	raw = textx.Trim(raw)
	if !ok || !moneyText.MatchString(raw) {
		return nil
	}
	d, _, err := apd.NewFromString(raw)
	if err != nil || new(apd.Decimal).Abs(d).Cmp(apd.New(maxSafe, 0)) > 0 {
		return nil
	}
	return d
}

func decimalText(d *apd.Decimal) *string {
	if d == nil {
		return nil
	}
	s := money.Text(d)
	return &s
}

// fixed 對應 toFixed()，不使用指數寫法。
func fixed(d *apd.Decimal) string {
	var r apd.Decimal
	r.Reduce(d)
	if r.IsZero() {
		return "0"
	}
	return r.Text('f')
}

var (
	issuedAt = regexp.MustCompile(`(?i)^\d{4}(?:-\d{2}-|/\d{2}/)\d{2}(?:[T ](?:[01]\d|2[0-3]):[0-5]\d(?::[0-5]\d(?:\.\d+)?)?(?:Z| ?[+-]\d{2}:?\d{2})?)?$`)
	zoned    = regexp.MustCompile(`(?:[zZ]|[+-]\d{2}:?\d{2})$`)
	// 兩種時刻的寫法，見 parseMoment。
	strictMoment = regexp.MustCompile(`^\d{4}-\d{2}-\d{2}[Tt](\d{2}):([0-5]\d)(?::([0-5]\d)(?:\.(\d+))?)?(?:[Zz]|([+-])([01]\d|2[0-3])(:?)([0-5]\d))$`)
	looseMoment  = regexp.MustCompile(`^\d{4}[-/]\d{2}[-/]\d{2}(?:\s+(\d{1,2}):([0-5]\d)(?::([0-5]\d)(?:\.(\d+))?)?)?\s*(?:[Zz]|([+-])(\d{2})(:?)(\d{2}))$`)
)

// taipeiDate 對應同名的 Node 函式。沒有時區時直接採用寫明的日期，有時區時換算成台北的日期。
func taipeiDate(value string) (string, bool) {
	date := strings.ReplaceAll(textx.Slice(value, 10), "/", "-")
	if !usertime.ValidDate(date) {
		return "", false
	}
	if !zoned.MatchString(value) {
		return date, true
	}
	at, ok := parseMoment(date, value)
	if !ok {
		return "", false
	}
	return usertime.TodayInTaipei(at), true
}

func normalizeItems(raw any) ([]providerItem, string, error) {
	if raw == nil {
		return []providerItem{}, "0", nil
	}
	rows, ok := raw.([]any)
	if !ok || len(rows) > maxItems {
		return nil, "", formatError()
	}
	type line struct {
		id, name       string
		quantity, unit *apd.Decimal
		subtotal       *apd.Decimal
	}
	c := apd.MakeErrDecimal(money.Default)
	lines := make([]line, len(rows))
	discounts := map[string]*apd.Decimal{} // 指定折抵某個品項的折扣
	var total apd.Decimal
	for i, input := range rows {
		row := object(input)
		l := line{
			id: textOf(first(row, "id", "item_id", "sequence"), 100), name: textOf(first(row, "name", "item_name", "description"), 200),
			quantity: moneyOf(first(row, "quantity", "qty")), unit: moneyOf(first(row, "unit_price", "unitPrice", "price")),
			subtotal: moneyOf(row["total_price"]),
		}
		if l.subtotal == nil {
			l.subtotal = moneyOf(first(row, "subtotal", "amount", "total"))
		}
		if l.subtotal == nil && l.quantity != nil && l.unit != nil {
			l.subtotal = new(apd.Decimal)
			c.Mul(l.subtotal, l.quantity, l.unit)
		}
		lines[i] = l
		if l.subtotal == nil || l.subtotal.Sign() >= 0 {
			continue
		}
		c.Sub(&total, &total, l.subtotal)
		if target := textOf(first(row, "applies_to_item_id", "discount_for_item_id"), 100); target != "" {
			if discounts[target] == nil {
				discounts[target] = new(apd.Decimal)
			}
			c.Sub(discounts[target], discounts[target], l.subtotal)
		}
	}
	items := []providerItem{}
	for _, l := range lines {
		if l.name == "" || l.subtotal != nil && l.subtotal.Sign() < 0 {
			continue
		}
		item := providerItem{Name: l.name, Quantity: decimalText(l.quantity), UnitPrice: decimalText(l.unit)}
		if l.subtotal != nil { // 只有名稱、沒有小計的品項仍可手動分攤
			var adjusted apd.Decimal
			adjusted.Set(l.subtotal)
			if off := discounts[l.id]; off != nil {
				c.Sub(&adjusted, l.subtotal, off)
			} else {
				c.Round(&adjusted, l.subtotal)
			}
			if adjusted.Sign() < 0 {
				adjusted.SetInt64(0)
			}
			item.Subtotal, item.AdjustedSubtotal = fixed(l.subtotal), fixed(&adjusted)
		}
		items = append(items, item)
	}
	return items, fixed(&total), c.Err()
}

var invoiceNumber = regexp.MustCompile(`^[A-Z]{2}\d{8}$`)

// normalizeInvoice 對應同名的 Node 函式。不是台幣的發票回傳 nil。
func normalizeInvoice(input any) (*providerInvoice, error) {
	in := object(input)
	currency := textx.Upper(textOf(first(in, "currency", "currency_code"), 8))
	if currency != "" && currency != "TWD" && currency != "NTD" {
		return nil, nil
	}
	out := &providerInvoice{InvoiceNumber: textx.Upper(textOf(first(in, "invoice_number", "invoiceNumber", "number", "invNum"), 40))}
	issued, _ := in["invoice_datetime"].(string)
	issued = textx.Trim(issued)
	dated := false
	if len(issued) <= maxIssuedLength && issuedAt.MatchString(issued) { // 符合格式的文字一定是 ASCII
		out.IssueDate, dated = taipeiDate(issued)
	}
	if !dated {
		issued = textOf(first(in, "issued_at", "issuedAt", "invoice_date", "date", "invDate"), maxIssuedLength)
		out.IssueDate, dated = taipeiDate(issued)
	}
	out.IssuedAt = issued

	total := moneyOf(in["price"])
	if total == nil || total.Sign() < 0 || !integral(total) {
		total = moneyOf(or(first(in, "total_amount", "totalAmount", "amount", "total"), object(in["payment"])["total"]))
	}
	if !invoiceNumber.MatchString(out.InvoiceNumber) || !dated || total == nil {
		return nil, formatError()
	}
	amount, err := total.Float64() // 和 Node 一樣先轉成浮點數，才判斷是不是整數
	if err != nil || !twdAmount(amount) {
		return nil, formatError()
	}
	out.InvoiceTotal = int64(amount)

	seller := object(in["seller"])
	out.SellerName = textOf(or(seller["name"], first(in, "seller_name", "sellerName", "merchant")), 200)
	out.SellerID = textOf(or(first(seller, "tax_id", "identifier", "id"), first(in, "seller_id", "sellerIdentifier")), 32)
	out.Items, out.DetailsDiscountTotal, err = normalizeItems(first(in, "items", "details", "line_items"))
	return out, err
}

func or(a, b any) any {
	if a != nil {
		return a
	}
	return b
}

func integral(d *apd.Decimal) bool {
	var r apd.Decimal
	r.Reduce(d)
	return r.Exponent >= 0
}

// pageNumber 對應 Number(value) 之後的安全整數檢查。
func pageNumber(paging map[string]any, key string, most int) (int, bool) {
	v, ok := paging[key]
	n := jsin.Number(v)
	if !ok || !twdAmount(n) || n > float64(most) {
		return 0, false
	}
	return int(n), true
}

// normalizePage 對應 normalizeInvoicePage。任何一張發票看不懂就整頁拒絕，不匯入一部分。
func normalizePage(value any, page int) (providerPage, error) {
	root := object(value)
	inner := first(root, "data", "result")
	data := object(inner)
	if inner == nil {
		data = root
	}
	list := first(data, "invoices", "items", "records")
	if list == nil {
		list = root["data"]
	}
	raw, isList := list.([]any)
	paging := object(or(data["paging"], root["paging"]))
	current, currentOK := pageNumber(paging, "current_page", maxPages)
	out := providerPage{raw: len(raw)}
	var pagesOK, countOK bool
	out.pages, pagesOK = pageNumber(paging, "total_pages", maxPages)
	out.totalCount, countOK = pageNumber(paging, "total_count", maxInvoices)
	if !isList || !currentOK || current != page || !pagesOK || !countOK ||
		(page > out.pages && (page != 1 || len(raw) > 0 || out.totalCount != 0)) {
		return out, formatError()
	}
	for _, row := range raw {
		invoice, err := normalizeInvoice(row)
		if err != nil {
			return out, err
		}
		if invoice != nil {
			out.invoices = append(out.invoices, *invoice)
		}
	}
	return out, nil
}

// parseMoment 對應 Date.parse。date 是 value 開頭的日期（YYYY-MM-DD，已經檢查過），結尾一定有時區。
//
// V8 有兩套規則。日期後面接 T 時只接受 ISO 8601：時區前不能有空白，時差不到 24 小時。
// 其他寫法較寬鬆：可以用 / 分隔、小時只寫一位、時區前有空白，時差也沒有上限。
// 上午、下午和 GMT 這類寫法 V8 也看得懂，但發票存摺不會用，這裡視為格式錯誤。
func parseMoment(date, value string) (time.Time, bool) {
	m := strictMoment.FindStringSubmatch(value)
	if m == nil {
		m = looseMoment.FindStringSubmatch(value)
	}
	day, err := time.Parse(time.DateOnly, date)
	if m == nil || err != nil {
		return time.Time{}, false
	}
	n := func(s string) int { v, _ := strconv.Atoi(s); return v } // 都是一到兩位數字，沒寫時是 0
	hour, minute, second, sign := n(m[1]), n(m[2]), n(m[3]), m[5]
	switch {
	case hour > 24,
		hour == 24 && (minute > 0 || second > 0 || strings.Trim(m[4][:min(3, len(m[4]))], "0") != ""), // 24 點只能是整點
		sign != "" && m[1] == "",    // 只有日期時，時區只能寫 Z
		m[7] == ":" && n(m[8]) > 59: // 沒有冒號時 V8 不檢查分鐘
		return time.Time{}, false
	}
	offset := time.Duration(n(m[6]))*time.Hour + time.Duration(n(m[8]))*time.Minute
	if sign == "-" {
		offset = -offset
	}
	return day.Add(time.Duration(hour)*time.Hour + time.Duration(minute)*time.Minute + time.Duration(second)*time.Second - offset), true
}
