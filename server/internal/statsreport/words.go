package statsreport

import (
	"fmt"
	"math"
	"strings"
	"time"

	"github.com/es94111/AssetPilot/server/internal/money"
)

// 這個檔案決定信裡說的話。規則：
//
//   - 先說資料裡看得到的事，不猜原因，也不評價花得對不對。
//   - 花得多不當成壞消息。日報通常沒有收入，不拿「花得比收入多」來說。
//   - 稱讚要有根據，例如真的少花了、真的留下了。
//   - 主旨與預覽文字不寫金額，鎖定畫面上看不到。
//   - 同樣的情況有幾種說法，依日期輪流，每天收到的人才不會一直看到同一句。

// names 是一種報表怎麼稱呼這一期、前一期與報表本身。
type names struct{ this, last, report string }

func (r report) names() names {
	switch r.kind {
	case weekly:
		return names{"這 7 天", "前 7 天", "每週收支報表"}
	case monthly:
		return names{monthName(r.period.start), monthName(r.compare.start), "每月收支報表"}
	}
	return names{"昨天", "前天", "每日收支報表"}
}

func dateParts(date string) (year, month, day int) {
	d, err := time.Parse(time.DateOnly, date)
	if err != nil {
		return 0, 0, 0
	}
	return d.Year(), int(d.Month()), d.Day()
}

func monthName(date string) string {
	_, m, _ := dateParts(date)
	return fmt.Sprintf("%d 月", m)
}

func shortDate(date string) string {
	_, m, d := dateParts(date)
	return fmt.Sprintf("%d/%d", m, d)
}

// longDate 例如 "12 月 22 日（週二）"。
func longDate(date string) string {
	_, m, d := dateParts(date)
	return fmt.Sprintf("%d 月 %d 日（週%s）", m, d, weekdayName(date))
}

// title 是這一期的日期，放在信的最上面和主旨。
func (r report) title() string {
	switch r.kind {
	case weekly:
		return shortDate(r.period.start) + "－" + shortDate(r.period.end)
	case monthly:
		y, m, _ := dateParts(r.period.start)
		return fmt.Sprintf("%d 年 %d 月", y, m)
	}
	return longDate(r.period.end)
}

// subject 把重點放在前面，手機才看得到。後面保留報表名稱，搜尋與郵件規則照常可用。
func (r report) subject(ledger string) string {
	ledger = oneLine(ledger)
	lead := r.title() + "的收支整理好了"
	switch r.kind {
	case weekly:
		lead = r.title() + " 這 7 天整理好了"
	case daily:
		lead = fmt.Sprintf("%s（%s）的收支整理好了", shortDate(r.period.end), weekdayName(r.period.end))
	}
	if ledger != "" {
		ledger = "（" + ledger + "）"
	}
	return lead + "｜" + r.names().report + ledger
}

func (r report) preheader() string {
	n := r.names()
	if r.count == 0 {
		return n.this + "沒有新的收支，這封信很短。"
	}
	text := fmt.Sprintf("%s記了 %d 筆", n.this, r.count)
	if quiet := r.quietDays(); r.kind != daily && len(quiet) > 0 {
		text += fmt.Sprintf("，有 %d 天沒有任何支出", len(quiet))
	}
	return text + "。"
}

func (r report) greeting(name string) string {
	hello := "晚安"
	switch {
	case r.hour >= 5 && r.hour < 11:
		hello = "早安"
	case r.hour >= 11 && r.hour < 18:
		hello = "午安"
	}
	return name + "，" + hello
}

// turn 依這一期的日期輪流選一句，同一期每次產生都一樣。
func (r report) turn(lines ...string) string {
	d, err := time.Parse(time.DateOnly, r.period.end)
	if err != nil {
		return lines[0]
	}
	n := int(d.Unix() / 86400)
	switch r.kind {
	case weekly:
		n /= 7
	case monthly:
		n = d.Year()*12 + int(d.Month())
	}
	return lines[((n%len(lines))+len(lines))%len(lines)]
}

// trend 是支出和前一期比起來的樣子。
type trend int

const (
	noTrend trend = iota // 前一期沒有完整的紀錄，不能比
	steady
	less
	more
)

// comparable 判斷能不能和前一期比。前一期還沒開始記帳，或只記了後面幾天時不能，否則一定會變成「多花了」。
func (r report) comparable() bool {
	return r.calendar.comparable() && r.totals.FirstDate <= r.compare.start
}

// 差多少才算有變化。日子越短起伏越大。
var threshold = map[string]float64{daily: 0.30, weekly: 0.15, monthly: 0.10}

func (r report) trend() trend {
	now, before := whole(r.totals.PeriodExpense), whole(r.totals.CompareExpense)
	if !r.comparable() || r.before == 0 || before <= 0 {
		return noTrend
	}
	switch share := (now - before) / before; {
	case share <= -threshold[r.kind]:
		return less
	case share >= threshold[r.kind]:
		return more
	}
	return steady
}

// whole 四捨五入到元，和畫面上的數字相同，才不會說少花了 NT$0。
func whole(v float64) float64 {
	if v = money.JSRound(v); v == 0 {
		return 0
	}
	return v
}

// after 把前一期的名稱接在中文後面，數字開頭時空一格，例如「比 10 月」、「比前 7 天」。
func after(word, name string) string {
	if name[0] >= '0' && name[0] <= '9' {
		return word + " " + name
	}
	return word + name
}

// opening 是天空上的那兩句話，用換行分開。第一句說事實，字比較大，手機上盡量一行放得下；第二句輕輕帶過。
func (r report) opening() (lead, mood string) {
	lead, mood, _ = strings.Cut(r.openingText(), "\n")
	return lead, mood
}

func (r report) openingText() string {
	for _, g := range r.goals {
		if g.Reached {
			return "「" + oneLine(g.Name) + "」達成了。\n這一路存到 " + nt(g.TargetAmount) + "，恭喜你。"
		}
	}
	if r.count == 0 {
		return r.quietOpening()
	}
	switch r.kind {
	case weekly:
		return r.weekOpening()
	case monthly:
		return r.monthOpening()
	}
	return r.dayOpening()
}

// oneLine 用在每一個使用者取的名稱與備註。名稱裡的換行不能在純文字版或主旨變成另外一行。
func oneLine(s string) string { return strings.Join(strings.Fields(s), " ") }

func (r report) quietOpening() string {
	switch r.kind {
	case weekly:
		return r.turn("這 7 天沒有新的收支。\n忙起來的時候，記帳可以先放著。", "這 7 天帳上很安靜。\n沒有新的收支，下一筆來了再記就好。")
	case monthly:
		return r.names().this + "沒有收支紀錄。\n想繼續的話，從下一筆開始就好。"
	}
	return r.turn("昨天帳上很安靜。\n沒有新的收支，想到漏了什麼再補就好。", "昨天沒有收支紀錄。\n沒花錢也好，還沒記也好，都沒關係。")
}

func (r report) dayOpening() string {
	income, expense, net := whole(r.totals.PeriodIncome), whole(r.totals.PeriodExpense), whole(r.periodNet)
	switch {
	case income > 0 && expense == 0:
		return r.turn("昨天有進帳，沒有花費。\n這樣的日子可以多來幾天。", "昨天只進不出。\n看著帳本，心情也輕一點。")
	case income > 0 && net > 0:
		return r.turn("昨天留下了 "+nt(net)+"。\n有進帳，扣掉花費還有剩。", "昨天進帳比花費多。\n一共留下 "+nt(net)+"。")
	case income > 0:
		return r.turn("昨天有進帳，也有花費。\n都替你整理好了。", "昨天錢有進有出。\n一起看看它們去了哪裡。")
	}
	switch r.trend() {
	case less:
		return r.turn("昨天花得比前天少。\n荷包鬆了一口氣。", "昨天的花費少了一些。\n是輕巧的一天。")
	case more:
		return r.turn("昨天花得比較多。\n一天的起伏很正常，放到整個月來看就好。", "昨天花得比前天多一些。\n看清楚了，就不用一直掛在心上。")
	case steady:
		return r.turn("昨天和前天花得差不多。\n日子過得很穩。", fmt.Sprintf("昨天的 %d 筆都整理好了。\n喝口水，慢慢看。", r.count))
	}
	return fmt.Sprintf("昨天的 %d 筆都收好了。\n慢慢看就好。", r.count)
}

func (r report) weekOpening() string {
	income, net := whole(r.totals.PeriodIncome), whole(r.periodNet)
	saved := whole(r.totals.CompareExpense) - whole(r.totals.PeriodExpense)
	if r.overspent() {
		return r.turn("這 7 天花得比收入多 "+nt(-net)+"。\n先看看錢去了哪裡，不用急著做決定。", "這 7 天支出比收入多。\n有些日子就是這樣，看清楚就好。")
	}
	switch r.trend() {
	case less:
		return r.turn("這 7 天比前 7 天少花了 "+nt(saved)+"。\n不管是刻意還是剛好，都值得開心一下。", "比前 7 天少花了 "+nt(saved)+"。\n這幾天，你把錢顧得很好。")
	case more:
		if len(r.categories) > 0 && !vague(r.categories[0].Name) {
			return r.turn("這 7 天比前 7 天多花了 "+nt(-saved)+"。\n最大一塊是"+oneLine(r.categories[0].Name)+"。知道錢去了哪裡，心裡就有底了。", "這 7 天花得比較多。\n生活有鬆有緊，先看清楚就很好了。")
		}
		return r.turn("這 7 天比前 7 天多花了 "+nt(-saved)+"。\n生活有鬆有緊，先看清楚就很好了。", "這 7 天花得比較多。\n生活有鬆有緊，先看清楚就很好了。")
	case steady, noTrend:
	}
	switch {
	case income > 0 && net > 0:
		return r.turn("這 7 天留下了 "+nt(net)+"。\n扣掉所有花費，這些是你的。", "這 7 天進帳比花費多。\n一共留下 "+nt(net)+"。")
	case r.trend() == steady:
		return r.turn("這 7 天和前 7 天差不多。\n步調很穩。", "花費和前 7 天差不多。\n穩穩的，也是一種本事。")
	}
	if r.totals.FirstDate > r.period.start { // 這 7 天的中間才開始記帳，下一封也還不能比
		return "這 7 天的花費都收好了。\n慢慢看就好。"
	}
	return "這 7 天先當起點。\n下次就有得比了。"
}

func (r report) monthOpening() string {
	n, net := r.names(), whole(r.periodNet)
	switch {
	case whole(r.totals.PeriodIncome) == 0:
		return r.spendingOpening()
	case r.overspent():
		return r.turn(n.this+"花得比收入多 "+nt(-net)+"。\n有些月份就是這樣，先看清楚錢去了哪裡。", n.this+"支出比收入多。\n辛苦了，先看清楚就好。")
	case net == 0:
		return n.this + "收支剛好打平。\n不多也不少。"
	case r.trend() == less:
		return n.this + "留下了 " + nt(net) + "。\n花得比 " + n.last + "少，辛苦了。"
	case r.trend() == more:
		return n.this + "留下了 " + nt(net) + "。\n花得比 " + n.last + "多一些，還是替自己留了一份。"
	}
	return r.turn(n.this+"留下了 "+nt(net)+"。\n一個月下來，辛苦了。", n.this+"還留下 "+nt(net)+"。\n扣掉所有花費，這是你替自己存下來的。")
}

// spendingOpening 是只有支出的月份，例如只記共同花費的帳本。不猜為什麼沒有收入。
func (r report) spendingOpening() string {
	n, diff := r.names(), whole(r.totals.PeriodExpense)-whole(r.totals.CompareExpense)
	switch r.trend() {
	case less:
		return r.turn(n.this+after("比", n.last)+"少花了 "+nt(-diff)+"。\n一個月下來，辛苦了。", n.this+"花得"+after("比", n.last)+"少。\n花費都整理在下面了。")
	case more:
		return r.turn(n.this+after("比", n.last)+"多花了 "+nt(diff)+"。\n花費都整理在下面了。", n.this+"花得比較多。\n有些月份就是這樣，先看清楚就好。")
	case steady:
		return r.turn(n.this+after("和", n.last)+"花得差不多。\n步調很穩。", n.this+"的花費"+after("和", n.last)+"差不多。\n都整理在下面了。")
	}
	return n.this + "只看到支出。\n花費都整理在下面了。"
}

// overspent 只用在週報與月報：有收入，但是花得比收入多。
func (r report) overspent() bool {
	return whole(r.totals.PeriodIncome) > 0 && whole(r.periodNet) < 0
}

// closing 是信最後的一句話，讓人看完就可以放下。
func (r report) closing() string {
	switch {
	case r.count == 0:
		return "帳本會一直在這裡，慢慢來就好。"
	case r.kind != daily && r.overspent():
		return r.turn("不好看的數字也看完了，這樣就很夠了。", "會看到這裡，就已經在照顧自己了。")
	case r.kind == weekly:
		return r.turn("這 7 天收好了，接下來從下一筆開始。", "數字先放這裡，不急著做什麼。", "生活有鬆有緊，帳也是。慢慢來就好。")
	case r.kind == monthly:
		return r.turn(r.names().this+"收好了，接下來從下一筆開始。", "一個月看完了，好好休息一下。")
	}
	return r.turn("一天的數字不代表什麼，看過就可以放下了。", "帳看完了，剩下的時間留給自己。", "昨天收好了，接下來慢慢來。")
}

// find 是一則小發現，Big 是左邊的大字。
type find struct{ Big, Text string }

const mostFinds = 3

// finds 挑出這一期值得一提的事。每一則都能從資料驗證，沒有就不寫。
func (r report) finds() (out []find) {
	if r.kind == daily || r.count == 0 {
		return nil
	}
	add := func(big, text string) { out = append(out, find{big, text}) }
	n, income, expense := r.names(), whole(r.totals.PeriodIncome), whole(r.totals.PeriodExpense)
	if r.kind == monthly {
		if net := whole(r.periodNet); income > 0 && net > 0 {
			if rate := math.Floor(net / income * 100); rate >= 1 {
				add(fmt.Sprintf("%.0f%%", rate), "的收入留了下來，沒有花掉。")
			}
		}
		if big, text := r.monthRecord(); text != "" {
			add(big, text)
		}
		if r.budget != nil && expense > 0 && expense <= whole(*r.budget) {
			add("沒超支", "總預算 "+nt(*r.budget)+"，最後還剩 "+nt(whole(*r.budget)-expense)+"。")
		}
	}
	if quiet := r.quietDays(); len(quiet) > 0 {
		text := "沒有任何支出。"
		if r.kind == weekly && len(quiet) <= 3 {
			days := make([]string, len(quiet))
			for i, d := range quiet {
				days[i] = "週" + weekdayName(d)
			}
			text = strings.Join(days, "、") + text
		}
		add(fmt.Sprintf("%d 天", len(quiet)), text)
	}
	if c, ok := r.biggestDrop(); ok {
		add(oneLine(c.Name), after("比", n.last)+"少花了 "+nt(whole(c.Before)-whole(c.Total))+"。")
	}
	if day, amount := r.biggestDay(); r.kind == weekly && expense > 0 && amount/expense >= 0.35 && amount < expense {
		add("週"+weekdayName(day), fmt.Sprintf("花得最多，%s，佔這 7 天的 %.0f%%。", nt(amount), money.JSRound(amount/expense*100)))
	}
	if len(out) < 2 {
		add(fmt.Sprintf("%d 筆", r.count), "收支都好好記下來了。")
	}
	return out[:min(len(out), mostFinds)]
}

// quietDays 是這一期沒有任何支出的日子。第一筆紀錄以前還沒開始記帳，不能算。
func (r report) quietDays() (out []string) {
	if r.kind == daily {
		return nil
	}
	spent := r.spentByDay()
	for _, d := range r.days() {
		if d >= r.totals.FirstDate && whole(spent[d]) == 0 {
			out = append(out, d)
		}
	}
	return out
}

func (r report) spentByDay() map[string]float64 {
	out := make(map[string]float64, len(r.daily))
	for _, d := range r.daily {
		out[d.Date] = d.Expense
	}
	return out
}

func (r report) biggestDay() (date string, amount float64) {
	for _, d := range r.daily {
		if v := whole(d.Expense); v > amount {
			date, amount = d.Date, v
		}
	}
	return date, amount
}

// vague 是說不出錢花在哪裡的分類。
func vague(name string) bool { return name == "其他" || name == "未分類" }

// biggestDrop 是比前一期少花最多的分類。少不到兩成或不到 100 元的不提，「其他」說不出是什麼也不提。
func (r report) biggestDrop() (best topCategory, ok bool) {
	if !r.comparable() {
		return best, false
	}
	for _, c := range r.categories {
		drop := whole(c.Before) - whole(c.Total)
		if !vague(c.Name) && drop >= 100 && drop >= c.Before*0.2 && drop > whole(best.Before)-whole(best.Total) {
			best, ok = c, true
		}
	}
	return best, ok
}

// monthRecord 比較最近幾個月。至少要有三個月的紀錄，才說最多或最少。
func (r report) monthRecord() (big, text string) {
	if len(r.months) < 3 {
		return "", ""
	}
	this := r.months[len(r.months)-1]
	if this.Month != r.period.start[:7] {
		return "", ""
	}
	lowest, highest := true, this.Income > this.Expense
	for _, m := range r.months[:len(r.months)-1] {
		lowest = lowest && whole(m.Expense) > whole(this.Expense)
		highest = highest && whole(m.Income-m.Expense) < whole(this.Income-this.Expense)
	}
	switch {
	case highest:
		return "第 1 名", fmt.Sprintf("最近有紀錄的 %d 個月裡，%s留下的錢最多。", len(r.months), r.names().this)
	case lowest && whole(this.Expense) > 0:
		return "最省", fmt.Sprintf("最近有紀錄的 %d 個月裡，%s花得最少。", len(r.months), r.names().this)
	}
	return "", ""
}
