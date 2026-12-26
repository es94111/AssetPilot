package statsreport

import (
	"cmp"
	"fmt"
	"math"
	"slices"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/design"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

// page 是信件範本要的內容，文字與金額都已經寫好。沒有內容的區塊是 nil 或空的，不會出現在信裡。
//
// HTML 版（mail.html.tmpl）與純文字版（mail.txt.tmpl）用同一份。
type page struct {
	Sky                                  design.Sky
	Report, Ledger, Title, Preheader     string
	Greeting, Lead, Mood, Closing        string
	Caption, Amount                      string // 主數字，例如「這 7 天花了」與 "6,240"
	Long                                 bool   // 主數字太長，要用小一點的字，手機才放得下
	Change                               string // 和前一期比
	Below                                string // 這一期沒有收支時，說明下面還有其他內容
	Flows                                []flow
	FindsTitle                           string
	Finds                                []find
	Week                                 []column
	Calendar                             *calendarView
	SpendingTitle                        string
	Spending                             []slice
	Rest                                 string // 沒有列出來的分類
	Months                               []monthColumn
	EntriesTitle, More                   string
	Entries                              []entry
	Month                                *monthView
	Goals                                []goalView
	Assets                               []asset
	Unpriced                             string // 沒有股價、沒有算進來的股票
	Link, Button, Settings, Range, Stock string
}

// flow 是一條收入或支出的長條。Bar 是 0 時只寫金額。
type flow struct {
	Name, Amount, Tone, Bar string
	Width                   int // 1 到 100
}

// column 是七天長條的一天。
type column struct {
	Weekday, Date, Amount, Tone string
	Height                      int
}

type calendarView struct {
	Weeks         [][7]cell
	Note, Busiest string
}

type cell struct{ Day, Tone string }

// slice 是一個分類。
type slice struct {
	Name, Amount, Note, Tone string
	Width                    int
}

type monthColumn struct {
	Name, Net       string
	Income, Expense int // 長條的高度
	Current         bool
}

type entry struct{ Name, Note, Amount, Tone string }

type monthView struct {
	Title, Top string
	Flows      []flow
	Budget     *budgetView
}

type budgetView struct {
	Total, Note, Tone string
	Width             int
}

type goalView struct {
	Name, Percent, Note, Tone string
	Width                     int
	Reached                   bool
}

// asset 是一個餘額或投資數字。Tag 是漲跌標籤，例如 "▲ 12.40%"。
type asset struct{ Name, Amount, Tag, Tone, Soft string }

// share 是長條的長度，1 到 100。有金額的至少看得出來。
func share(v, largest float64) int {
	if largest <= 0 || v <= 0 {
		return 0
	}
	return int(min(100, max(2, money.JSRound(v/largest*100))))
}

func height(v, largest float64, tallest int) int {
	if largest <= 0 || v <= 0 {
		return 0
	}
	return max(4, int(money.JSRound(v/largest*float64(tallest))))
}

func (r report) page(to Reader, origin string) page {
	name := oneLine(textx.Trim(to.Name))
	if name == "" {
		name, _, _ = strings.Cut(to.Address, "@")
	}
	n := r.names()
	p := page{
		Sky: design.SkyAt(r.hour), Report: n.report, Ledger: oneLine(to.Ledger), Title: r.title(), Preheader: r.preheader(),
		Greeting: r.greeting(cmp.Or(name, "你好")), Closing: r.closing(),
		Finds: r.finds(), FindsTitle: n.this + "的小發現",
		Goals: r.goalViews(), Assets: r.assets(), Months: r.monthColumns(),
		Range: "統計 " + shortDate(r.period.start) + "－" + shortDate(r.period.end) + "，" + shortDate(r.today) + " 寄出。",
	}
	p.Lead, p.Mood = r.opening()
	if r.kind == daily {
		p.Range = "統計 " + shortDate(r.period.end) + " 一整天，" + shortDate(r.today) + " 寄出。"
	}
	if r.stock.count > 0 {
		p.Stock = "股票用最近一次更新的價格計算，不是投資建議。"
	}
	if r.stock.unpriced > 0 {
		p.Unpriced = fmt.Sprintf("%d 檔還沒有股價，沒有算進來。", r.stock.unpriced)
	}
	if r.count > 0 {
		r.fillMain(&p, n)
		r.fillSpending(&p, n)
	}
	if r.kind != monthly {
		p.Month = r.monthView()
	}
	if r.count == 0 && (p.Month != nil || len(p.Months)+len(p.Goals)+len(p.Assets) > 0 || p.Unpriced != "") {
		p.Below = "帳本其他的部分，還是替你整理在下面。"
	}
	if origin != "" {
		p.Link, p.Button, p.Settings = origin+"/finance/reports", "看完整報表", origin+"/settings/notifications"
		if r.kind == daily {
			p.Link, p.Button = origin+"/finance/transactions", "看所有交易"
		}
	}
	return p
}

// fillMain 填入主數字。日報與週報是花了多少，月報是留下多少；沒有收入或沒有支出時改寫有的那一個。
func (r report) fillMain(p *page, n names) {
	t := r.totals
	income, expense, net := whole(t.PeriodIncome), whole(t.PeriodExpense), whole(r.periodNet)
	switch {
	case r.kind == monthly && income > 0 && net >= 0:
		p.Caption, p.Amount = n.this+"留下了", digits(net)
	case r.kind == monthly && income > 0:
		p.Caption, p.Amount = n.this+"支出比收入多", digits(-net)
	case expense == 0 && income > 0:
		p.Caption, p.Amount = n.this+"進帳", digits(income)
	default:
		p.Caption, p.Amount = n.this+"花了", digits(expense)
	}
	p.Long = len(p.Amount) > len("12,345,678")
	if before := whole(t.CompareExpense); r.comparable() && r.before > 0 && before > 0 && expense > 0 {
		what := ""
		if r.kind == monthly && income > 0 {
			what = "支出"
		}
		switch diff := expense - before; {
		case diff == 0:
			p.Change = what + after("和", n.last) + "一樣多"
		case diff < 0:
			p.Change = "↓ " + what + after("比", n.last) + "少 " + nt(-diff) + percent(-diff/before)
		default:
			p.Change = "↑ " + what + after("比", n.last) + "多 " + nt(diff) + percent(diff/before)
		}
	}
	if income > 0 && expense > 0 {
		p.Flows = flows(income, expense)
		if r.kind != monthly {
			p.Flows = append(p.Flows, flow{Name: "結餘", Amount: digits(net), Tone: design.Color("text")})
		}
	}
}

// percent 接在差額後面。超過一倍，或不到 0.5% 時，百分比幫不上忙，只留金額。
func percent(share float64) string {
	pct := money.JSRound(share * 100)
	if share > 1 || pct < 1 {
		return ""
	}
	return fmt.Sprintf("（%.0f%%）", pct)
}

func flows(income, expense float64) []flow {
	largest := max(income, expense)
	return []flow{
		{Name: "收入", Amount: "+" + digits(income), Tone: design.Color("income"), Bar: design.Color("income"), Width: share(income, largest)},
		{Name: "支出", Amount: digits(-expense), Tone: design.Color("text"), Bar: design.Color("expenseChart"), Width: share(expense, largest)},
	}
}

func (r report) fillSpending(p *page, n names) {
	switch r.kind {
	case daily:
		p.EntriesTitle = "昨天的每一筆"
		for _, t := range r.recent {
			p.Entries = append(p.Entries, newEntry(t.Type, t.Note, t.Category, "", t.Amount))
		}
		if hidden := r.count - len(r.recent); hidden > 0 {
			p.More = fmt.Sprintf("還有 %d 筆，在交易頁可以看到全部。", hidden)
		}
		return
	case weekly:
		p.Week = r.weekColumns()
	case monthly:
		p.Calendar = r.calendarView()
	}
	p.EntriesTitle = "比較大的幾筆"
	for _, t := range r.largest {
		p.Entries = append(p.Entries, newEntry(t.Type, t.Note, t.Category, t.Date, t.Amount))
	}
	p.SpendingTitle = n.this + "花在哪裡"
	p.Spending, p.Rest = r.slices(n)
}

const longestNote = 40

// newEntry 的第一行是備註，沒有備註時是分類，和交易頁相同。
func newEntry(kind, note, category, date string, amount float64) entry {
	category = cmp.Or(oneLine(category), "未分類")
	note = oneLine(note)
	if text := []rune(note); len(text) > longestNote {
		note = string(text[:longestNote]) + "…"
	}
	e := entry{Name: cmp.Or(note, category), Amount: digits(-amount), Tone: design.Color("text")}
	if kind == "income" {
		e.Amount, e.Tone = "+"+digits(amount), design.Color("income")
	}
	var below []string
	if note != "" {
		below = append(below, category)
	}
	if date != "" {
		below = append(below, shortDate(date)+"（"+weekdayName(date)+"）")
	}
	e.Note = strings.Join(below, " · ")
	return e
}

const tallestDay = 84

func (r report) weekColumns() []column {
	spent := r.spentByDay()
	top, largest := r.biggestDay()
	if largest == 0 {
		return nil
	}
	out := make([]column, 0, 7)
	for _, d := range r.days() {
		_, _, day := dateParts(d)
		c := column{Weekday: weekdayName(d), Date: fmt.Sprint(day), Amount: brief(spent[d]), Height: height(whole(spent[d]), largest, tallestDay),
			Tone: design.Mix(design.Color("expenseChart"), design.Color("surface"), 0.45)}
		if d == top {
			c.Tone = design.Color("expenseChart")
		}
		out = append(out, c)
	}
	return out
}

// heat 是月曆每一級的底色，第 0 級是沒有支出。比例和網站的月曆相同，見 charts.module.css。
var heat = func() (out []string) {
	out = append(out, design.Color("surface2"))
	for _, s := range []float64{0.09, 0.18, 0.28, 0.39, 0.51} {
		out = append(out, design.Mix(design.Color("expenseChart"), design.Color("surface"), s))
	}
	return out
}()

// heatLevels 對應 lib/chartScale.ts 的 rankLevels：依有花錢那幾天的排名分成 1 到 5 級。
// 用排名而不是金額比例，付房租那天才不會讓其他日子都變成白色。
func heatLevels(spent map[string]float64) map[string]int {
	var sorted []float64
	for _, v := range spent {
		if v > 0 {
			sorted = append(sorted, v)
		}
	}
	slices.Sort(sorted)
	out := map[string]int{}
	for date, v := range spent {
		if v <= 0 {
			continue
		}
		first, _ := slices.BinarySearch(sorted, v)
		last := first
		for last+1 < len(sorted) && sorted[last+1] == v {
			last++
		}
		if last == len(sorted)-1 && sorted[0] != v {
			out[date] = 5
			continue
		}
		out[date] = max(1, int(math.Ceil(float64(first+last+1)/2/float64(len(sorted))*5)))
	}
	return out
}

func (r report) calendarView() *calendarView {
	top, largest := r.biggestDay()
	if largest == 0 {
		return nil
	}
	spent := map[string]float64{}
	for date, v := range r.spentByDay() {
		spent[date] = whole(v)
	}
	levels := heatLevels(spent)
	v := &calendarView{Busiest: "花最多的是 " + longDate(top) + "，" + nt(largest) + "。"}
	v.Note = "顏色越深，那天花得越多。" + v.Busiest
	var week [7]cell
	at := 0
	for i, d := range r.days() {
		if i == 0 {
			at = strings.Index("一二三四五六日", weekdayName(d)) / len("一")
		}
		week[at] = cell{Day: fmt.Sprint(i + 1), Tone: heat[levels[d]]}
		if at++; at == 7 {
			v.Weeks, week, at = append(v.Weeks, week), [7]cell{}, 0
		}
	}
	if at > 0 {
		v.Weeks = append(v.Weeks, week)
	}
	return v
}

func (r report) slices(n names) (out []slice, rest string) {
	total, others := 0.0, 0.0
	for _, c := range r.categories {
		total += c.Total
	}
	if whole(total) <= 0 {
		return nil, ""
	}
	for i, c := range r.categories {
		if i >= topCount {
			others += c.Total
			continue
		}
		s := slice{Name: oneLine(c.Name), Amount: digits(c.Total), Tone: design.CategoryColor(c.Name, c.Color), Width: share(c.Total, r.categories[0].Total)}
		s.Note = fmt.Sprintf("佔 %.0f%%", money.JSRound(c.Total/total*100))
		if r.trend() != noTrend {
			switch diff := whole(c.Total) - whole(c.Before); {
			case whole(c.Before) == 0:
				s.Note += " · " + n.last + "沒有花"
			case diff == 0:
				s.Note += " · " + after("和", n.last) + "一樣"
			case diff < 0:
				s.Note += " · " + after("比", n.last) + "少 " + digits(-diff)
			default:
				s.Note += " · " + after("比", n.last) + "多 " + digits(diff)
			}
		}
		out = append(out, s)
	}
	if hidden := len(r.categories) - topCount; hidden > 0 {
		rest = fmt.Sprintf("其他 %d 類一共 %s。", hidden, nt(others))
	}
	return out, rest
}

const tallestMonth = 72

func (r report) monthColumns() []monthColumn {
	if len(r.months) < 2 {
		return nil
	}
	largest := 0.0
	for _, m := range r.months {
		largest = max(largest, m.Income, m.Expense)
	}
	out := make([]monthColumn, len(r.months))
	for i, m := range r.months {
		out[i] = monthColumn{
			Name: strings.ReplaceAll(monthName(m.Month+"-01"), " ", ""), Net: brief(m.Income - m.Expense), Current: m.Month == r.period.start[:7],
			Income: height(m.Income, largest, tallestMonth), Expense: height(m.Expense, largest, tallestMonth),
		}
		if whole(m.Income-m.Expense) > 0 {
			out[i].Net = "+" + out[i].Net
		}
	}
	return out
}

// monthView 是日報與週報附上的這個月。和首頁一樣包含日期在今天以後的紀錄，所以不能寫「到目前為止」或「用了」。
func (r report) monthView() *monthView {
	income, expense := whole(r.totals.MonthIncome), whole(r.totals.MonthExpense)
	if income == 0 && expense == 0 && r.budget == nil {
		return nil
	}
	v := &monthView{Title: monthName(r.today) + "的收支", Flows: append(flows(income, expense), flow{Name: "結餘", Amount: digits(r.net), Tone: design.Color("text")})}
	if income == 0 {
		v.Flows = []flow{{Name: "支出", Amount: digits(-expense), Tone: design.Color("text")}} // 只有一個數字，不用比長短
	}
	if r.budget != nil {
		b := &budgetView{Total: nt(*r.budget), Tone: design.Color("text"), Width: share(expense, *r.budget)}
		if left := whole(*r.budget) - expense; left >= 0 {
			b.Note = fmt.Sprintf("支出佔 %.0f%%，還有 %s", math.Floor(expense / *r.budget * 100), nt(left))
		} else {
			b.Tone, b.Note = design.Color("warn"), "超出 "+nt(-left)
		}
		v.Budget = b
	}
	if r.kind == daily && expense > 0 {
		var top []string
		for _, c := range r.categories[:min(3, len(r.categories))] {
			top = append(top, oneLine(c.Name)+" "+digits(c.Total))
		}
		v.Top = strings.Join(top, "、")
	}
	return v
}

const mostGoals = 3

func (r report) goalViews() (out []goalView) {
	for _, g := range r.goals[:min(len(r.goals), mostGoals)] {
		pct := math.Floor(g.ProgressPercent)
		if !g.Reached {
			pct = min(pct, 99) // 進度取到小數第 1 位，99.97% 會變成 100
		}
		v := goalView{Name: oneLine(g.Name), Tone: design.Color("text"), Percent: fmt.Sprintf("%.0f%%", pct), Width: share(g.ContributedAmount, g.TargetAmount), Reached: g.Reached}
		if g.Reached {
			v.Note = "達成了，一共 " + nt(g.TargetAmount) + "。"
		} else {
			v.Note = "已經有 " + nt(g.ContributedAmount) + "，還差 " + nt(g.RemainingAmount) + "。"
			if whole(g.Gained) > 0 {
				v.Note = r.names().this + "前進了 " + nt(g.Gained) + "，還差 " + nt(g.RemainingAmount) + "。"
			}
		}
		out = append(out, v)
	}
	return out
}

func (r report) assets() (out []asset) {
	ink := design.Color("text")
	for _, b := range r.balances {
		name := "帳戶餘額"
		if b.currency != "TWD" {
			name = b.currency + " 帳戶"
		}
		out = append(out, asset{Name: name, Amount: inCurrency(b.amount, b.currency), Tone: ink})
	}
	h := r.stock
	if h.count == 0 {
		return out
	}
	gain := asset{Name: "帳面損益", Amount: digits(h.unrealized), Tone: ink}
	mark := ""
	if v := whole(h.unrealized); v > 0 {
		gain.Amount, gain.Tone, gain.Soft, mark = "+"+gain.Amount, design.Color("up"), design.Color("upSoft"), "▲ "
	} else if v < 0 {
		gain.Tone, gain.Soft, mark = design.Color("down"), design.Color("downSoft"), "▼ "
	}
	if h.returnPct != nil && mark != "" {
		gain.Tag = mark + money.Fixed2(math.Abs(*h.returnPct)) + "%"
	}
	out = append(out, asset{Name: fmt.Sprintf("股票市值（%d 檔）", h.count), Amount: nt(h.value), Tone: ink})
	if r.kind == monthly {
		out = append(out, asset{Name: "投入成本", Amount: nt(h.cost), Tone: ink})
	}
	return append(out, gain)
}
