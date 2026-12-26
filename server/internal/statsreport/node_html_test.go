package statsreport

import (
	"fmt"
	"regexp"
	"strconv"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/store"
)

const (
	border = "#e2e8f0"
	muted  = "#64748b"
	ink    = "#0f172a"
	green  = "#16a34a"
	red    = "#dc2626"
)

// 這個檔案是 Node 的 renderStatsEmailHtml，只用來核對數字。
//
// 現在寄出的信換了版面，不再和 Node 逐字相同。但是日期範圍、金額、增減、分類、餘額與持股損益仍然要一樣，
// 所以保留舊版面，把 assemble 算好的內容排成舊的樣子，再和 Node 逐字比對。

// nodeWords 是三種報表各自的文字，取自 lib/i18n/dictionaries/zh-TW.ts 的 notifications。
type nodeWords struct{ title, subject, heading, meta, banner, lead, compare, empty, recent string }

var nodeTexts = map[string]nodeWords{
	daily: {
		title: "每日收支報表", subject: "每日收支報表｜{date}（週{weekday}）",
		heading: "{name}，{date}（週{weekday}）的收支", meta: "📅 報表日 {date}　·　寄送日 {sendDate}",
		banner: "統計昨日（{date} 週{weekday}）整日收支，今日（{sendDate}）寄出",
		lead:   "昨日", compare: "對比前日", empty: "昨日（{date}）沒有交易", recent: "昨日交易",
	},
	weekly: {
		title: "每週收支報表", subject: "每週收支報表｜{start} ~ {end}",
		heading: "{name}，{start} ~ {end} 的收支", meta: "📅 報表區間 {start} ~ {end}　·　寄送日 {sendDate}",
		banner: "統計過去 7 日（{start} ~ {end}，共 7 天）收支，今日（{sendDate}）寄出",
		lead:   "本週", compare: "對比上週", empty: "過去 7 日（{start} ~ {end}）沒有交易", recent: "本週交易",
	},
	monthly: {
		title: "每月收支報表", subject: "每月收支報表｜{month}",
		heading: "{name}，{month} 月的收支", meta: "📅 報表月 {month}　·　寄送日 {sendDate}",
		banner: "統計上月（{month}，{start} ~ {end}）整月收支，本月（{sendDate}）寄出",
		lead:   "上月", compare: "對比上月", empty: "上月（{month}）沒有交易", recent: "上月交易",
	},
}

// fill 對應 t(文字, 變數)，只代入 template 用到的變數。只有標題會用到 name，而且它最先代入：
// 名稱裡剛好寫了標題也用到的 {date}，一樣會被換掉，與 Node 相同。
func (r report) fill(template, name string) string {
	text := template
	for _, v := range [][2]string{
		{"{name}", name}, {"{date}", r.period.end}, {"{weekday}", weekdayName(r.period.end)}, {"{sendDate}", r.today},
		{"{month}", r.period.start[:7]}, {"{start}", r.period.start}, {"{end}", r.period.end},
	} {
		if strings.Contains(template, v[0]) {
			text = strings.ReplaceAll(text, v[0], v[1])
		}
	}
	return text
}

func (r report) nodeSubject() string { return r.fill(nodeTexts[r.kind].subject, "") }

var escape = strings.NewReplacer("&", "&amp;", "<", "&lt;", ">", "&gt;", `"`, "&quot;", "'", "&#39;").Replace

// amount 對應 formatAmount，例如 "TWD -1,200"。
func amount(value float64, currency string) string {
	if value == 0 {
		value = 0 // 去掉 -0 的負號，對應 Number(value) || 0
	}
	n := money.JSRound(value)
	if n == 0 && value < 0 {
		return currency + " -0" // JavaScript 的 Math.round(-0.4) 是 -0，toLocaleString 會寫出負號
	}
	return currency + " " + strings.Replace(money.FormatLedger(n, "TWD"), "NT$ ", "", 1)
}

func twd(value float64) string { return amount(value, "TWD") }

func color(good bool) string {
	if good {
		return green
	}
	return red
}

func inkOrRed(value float64) string {
	if value >= 0 {
		return ink
	}
	return red
}

func plus(show bool) string {
	if show {
		return "+"
	}
	return ""
}

// fixed2 對應 toFixed(2)，money.Fixed2 只接受非負數。
func fixed2(x float64) string {
	if x < 0 {
		return "-" + money.Fixed2(-x)
	}
	return money.Fixed2(x)
}

// pill 對應 changePill。lower 表示數字下降才是好事。
func pill(pct *float64, lower bool, label string) string {
	if pct == nil {
		return `<span style="font-size:11px;color:#64748b">` + label + ` --</span>`
	}
	rounded := money.JSRound(float64(*pct*10)) / 10
	tone := muted
	if rounded != 0 {
		tone = color((rounded > 0) != lower)
	}
	return fmt.Sprintf(`<span style="font-size:11px;color:%s">%s %s%s%%</span>`, tone, label, plus(rounded > 0), store.JSNumber(rounded))
}

func kpi(label, value, tone, change string) string {
	return `<td width="33%" style="padding:0 5px"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="border:1px solid ` + border +
		`;border-radius:12px;background:#fff"><tr><td style="padding:16px 12px;text-align:center"><div style="font-size:11px;color:` + muted +
		`;font-weight:700;letter-spacing:.08em">` + label + `</div><div style="font-size:20px;color:` + tone + `;font-weight:800;margin-top:6px">` + value +
		`</div><div style="margin-top:8px">` + change + `</div></td></tr></table></td>`
}

func heading(text string) string {
	return `<h2 style="font-size:16px;margin:24px 0 10px;color:` + ink + `">` + text + `</h2>`
}

const tableOpen = `<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="border:1px solid ` + border + `;border-radius:12px;overflow:hidden">`

// nodeHTML 對應 renderStatsEmailHtml。
func (r report) nodeHTML(name, address string) string {
	if name == "" {
		name, _, _ = strings.Cut(address, "@")
	}
	if name == "" {
		name = "使用者"
	}
	w, t := nodeTexts[r.kind], r.totals
	var b strings.Builder
	b.WriteString(`<!doctype html><html><body style="margin:0;background:#f1f5f9;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',sans-serif;color:` + ink +
		`"><table role="presentation" width="100%" cellpadding="0" cellspacing="0"><tr><td align="center" style="padding:24px 12px"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:680px;background:#ffffff;border-radius:18px;overflow:hidden"><tr>`)
	b.WriteString(`<td bgcolor="#4f46e5" style="padding:26px 24px;color:#ffffff;background-color:#4f46e5;background:#4f46e5 linear-gradient(135deg,#4f46e5,#7c3aed,#a855f7)"><div style="font-size:13px;letter-spacing:.08em;opacity:.9;font-weight:700">AssetPilot · ` + w.title +
		`</div><h1 style="margin:10px 0 0;font-size:25px;line-height:1.3">` + r.fill(w.heading, escape(name)) +
		`</h1><div style="display:inline-block;margin-top:14px;padding:7px 13px;background:rgba(255,255,255,.16);border-radius:999px;font-size:13px">` + r.fill(w.meta, "") + `</div></td>`)
	b.WriteString(`</tr><tr><td style="padding:22px 18px">`)
	b.WriteString(`<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#eef2ff;border:1px solid #c7d2fe;border-radius:12px;margin-bottom:18px"><tr><td style="padding:13px 16px;font-size:13px;color:#3730a3;line-height:1.6">` + r.fill(w.banner, "") + `</td></tr></table>`)
	b.WriteString(`<table role="presentation" width="100%"><tr>` +
		kpi(w.lead+"收入", twd(t.PeriodIncome), green, pill(r.incomeChange, false, w.compare)) +
		kpi(w.lead+"支出", twd(t.PeriodExpense), red, pill(r.expenseChange, true, w.compare)) +
		kpi(w.lead+"淨額", twd(r.periodNet), inkOrRed(r.periodNet), pill(r.netDiff, false, w.compare)) + `</tr></table>`)
	if r.kind == weekly {
		b.WriteString(r.nodeDayTable())
	}
	if r.kind != monthly {
		b.WriteString(r.nodeMonthTable())
	}
	b.WriteString(heading("帳戶餘額") + tableOpen + r.balanceRows() + `</table>`)
	top := "本月支出 Top 5"
	if r.kind == monthly {
		top = r.period.start[:7] + " 月支出 Top 5"
	}
	b.WriteString(heading(top) + tableOpen + categoryRows(r.categories) + `</table>`)
	b.WriteString(heading(w.recent) + tableOpen + r.recentRows(r.fill(w.empty, "")) + `</table>`)
	b.WriteString(r.stock.block())
	b.WriteString(`</td></tr></table></td></tr></table></body></html>`)
	return b.String()
}

// nodeDayTable 是週報的每日明細，固定 7 列，沒有交易的日期補 0。
func (r report) nodeDayTable() string {
	byDate := map[string]dbq.StatsReportDailyRow{}
	for _, d := range r.daily {
		byDate[d.Date] = d
	}
	const head = `<td style="padding:9px 14px;border-bottom:1px solid ` + border + `;background:#f8fafc;`
	const label = `color:` + muted + `;font-size:12px;font-weight:700">`
	const cell = `<td style="padding:9px 14px;border-bottom:1px solid ` + border + `;`
	var b strings.Builder
	b.WriteString(heading("每日明細") + tableOpen + `<tr>` + head + label + `日期</td>`)
	for _, name := range []string{"收入", "支出", "淨額"} {
		b.WriteString(head + `text-align:right;` + label + name + `</td>`)
	}
	b.WriteString(`</tr>`)
	for i := range 7 {
		date := addDays(r.period.start, i)
		d := byDate[date]
		net := d.Income - d.Expense
		b.WriteString(`<tr>` + cell + `color:` + ink + `;font-size:13px">` + date + `<span style="color:#94a3b8"> 週` + weekdayName(date) + `</span></td>` +
			cell + `text-align:right;color:` + green + `;font-size:13px">` + twd(d.Income) + `</td>` +
			cell + `text-align:right;color:` + red + `;font-size:13px">` + twd(d.Expense) + `</td>` +
			cell + `text-align:right;font-weight:700;color:` + inkOrRed(net) + `;font-size:13px">` + twd(net) + `</td></tr>`)
	}
	b.WriteString(`</table>`)
	return b.String()
}

// nodeMonthTable 是日報與週報附上的本月累計。
func (r report) nodeMonthTable() string {
	const line = `border-bottom:1px solid ` + border + `;`
	row := func(name, value, tone, line string) string {
		return `<tr><td style="padding:10px 14px;` + line + `color:` + muted + `;font-weight:700">` + name + `</td><td style="padding:10px 14px;` + line +
			`text-align:right;font-weight:800;color:` + tone + `">` + value + `</td></tr>`
	}
	return heading("本月累計（"+r.month+"）") + tableOpen + row("收入", twd(r.totals.MonthIncome), green, line) +
		row("支出", twd(r.totals.MonthExpense), red, line) + row("淨額", twd(r.net), inkOrRed(r.net), "") + `</table>`
}

func (r report) balanceRows() string {
	if len(r.balances) == 0 {
		return `<tr><td colspan="2" style="padding:14px;text-align:center;color:#94a3b8">尚無帳戶</td></tr>`
	}
	const cell = `<td style="padding:10px 14px;border-bottom:1px solid ` + border + `;`
	var b strings.Builder
	for _, v := range r.balances {
		b.WriteString(`<tr>` + cell + `color:` + muted + `;font-weight:700">` + escape(v.currency) + `</td>` +
			cell + `text-align:right;font-weight:800;color:` + ink + `">` + escape(amount(v.amount, v.currency)) + `</td></tr>`)
	}
	return b.String()
}

var hexColor = regexp.MustCompile(`(?i)^#[0-9a-f]{3,8}$`)

func categoryRows(categories []topCategory) string {
	if len(categories) == 0 {
		return `<tr><td style="padding:14px;text-align:center;color:#94a3b8">尚無支出紀錄</td></tr>`
	}
	largest := 0.0
	for _, c := range categories {
		largest = max(largest, c.Total)
	}
	var b strings.Builder
	for i, c := range categories {
		width, tone := 0.0, "#94a3b8"
		if largest > 0 {
			width = money.JSRound(float64(c.Total/largest) * 100)
		}
		if hexColor.MatchString(c.Color) {
			tone = c.Color
		}
		b.WriteString(`<tr><td style="padding:11px 14px;border-bottom:1px solid ` + border + `"><table role="presentation" width="100%" style="table-layout:fixed"><tr><td width="60%" style="color:` + ink + `">` +
			strconv.Itoa(i+1) + `. ` + escape(c.Name) + `</td><td width="40%" style="text-align:right;font-weight:800">` + twd(c.Total) +
			`</td></tr></table><div style="height:6px;background:#f1f5f9;border-radius:999px;margin-top:6px"><div style="height:6px;width:` + string(store.JSNumber(width)) +
			`%;background:` + tone + `;border-radius:999px"></div></div></td></tr>`)
	}
	return b.String()
}

func (r report) recentRows(empty string) string {
	if len(r.recent) == 0 {
		return `<tr><td colspan="2" style="padding:14px;text-align:center;color:#94a3b8">` + empty + `</td></tr>`
	}
	var b strings.Builder
	for _, t := range r.recent {
		category, sign := t.Category, "-"
		if category == "" {
			category = "未分類"
		}
		if t.Type == "income" {
			sign = "+"
		}
		b.WriteString(`<tr><td style="padding:10px 14px;border-bottom:1px solid ` + border + `"><div style="font-weight:700;color:` + ink + `">` + escape(category) +
			`</div><div style="font-size:12px;color:#94a3b8">` + escape(t.Date) + ` ` + escape(t.Note) + `</div></td><td style="padding:10px 14px;border-bottom:1px solid ` + border +
			`;text-align:right;font-weight:800;color:` + color(t.Type == "income") + `">` + sign + twd(t.Amount) + `</td></tr>`)
	}
	return b.String()
}

func (h holdings) block() string {
	if h.count == 0 {
		return ""
	}
	rate, tone := "--", green
	if h.returnPct != nil {
		rate = plus(*h.returnPct >= 0) + fixed2(*h.returnPct) + "%"
		tone = color(*h.returnPct >= 0)
	}
	gain := h.unrealized
	const value = ` style="text-align:right;font-weight:800`
	row := func(width [2]string, name, style, text string) string {
		return `<tr><td` + width[0] + ` style="padding:8px 0;color:` + muted + `">` + name + `</td><td` + width[1] + value + style + `">` + text + `</td></tr>`
	}
	none := [2]string{}
	return heading("股票投資") + `<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#f8fafc;border:1px solid ` + border +
		`;border-radius:12px"><tr><td style="padding:16px"><table role="presentation" width="100%">` +
		row([2]string{` width="55%"`, ` width="45%"`}, "總成本", "", twd(h.cost)) + row(none, "市值", "", twd(h.value)) +
		row(none, "未實現損益", `;color:`+color(gain >= 0), plus(gain >= 0)+twd(gain)) +
		row(none, "報酬率", `;color:`+tone, rate) + `</table></td></tr></table>`
}
