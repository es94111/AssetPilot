package statsreport

import (
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/dbq"
)

// say 組出一期的報表，只填收支與筆數。
func say(t *testing.T, freq string, at time.Time, income, expense, beforeExpense float64, count, before int) report {
	t.Helper()
	c, err := newCalendar(freq, "Asia/Taipei", at)
	if err != nil {
		t.Fatal(err)
	}
	r, err := assemble(c, figures{totals: dbq.StatsReportTotalsRow{PeriodIncome: income, PeriodExpense: expense, CompareExpense: beforeExpense}, count: count, before: before})
	if err != nil {
		t.Fatal(err)
	}
	return r
}

// 每一種情況在連續幾期裡輪流用的每一句，都要符合那個情況，而且真的會換句話。
func TestOpeningFitsTheNumbers(t *testing.T) {
	for _, c := range []struct {
		name, freq              string
		income, expense, before float64
		count, countBefore      int
		any                     []string // 每一句至少要有其中一個詞
		never                   []string
	}{
		{"日報沒有紀錄", daily, 0, 0, 500, 0, 2, []string{"沒有新的收支", "沒有收支紀錄"}, []string{"少", "NT$"}},
		{"日報只有收入", daily, 900, 0, 500, 1, 2, []string{"沒有花費", "只進不出"}, []string{"少"}},
		{"日報有剩", daily, 900, 400, 500, 2, 2, []string{"NT$500"}, []string{"−"}},
		{"日報收入比較少也不當成壞消息", daily, 100, 400, 500, 2, 2, []string{"有進帳", "有進有出"}, []string{"比收入多", "NT$"}},
		{"日報少很多", daily, 0, 300, 1000, 2, 2, []string{"少"}, []string{"多"}},
		{"日報多很多", daily, 0, 1000, 300, 2, 2, []string{"花得比較多", "花得比前天多"}, []string{"少"}},
		{"日報差不多", daily, 0, 1000, 900, 4, 2, []string{"差不多", "4 筆"}, []string{"少", "多一"}},
		{"日報沒得比", daily, 0, 1000, 0, 4, 0, []string{"4 筆"}, []string{"前天"}},
		{"週報少很多", weekly, 0, 5000, 8000, 9, 9, []string{"少花了 NT$3,000"}, []string{"多"}},
		{"週報花得比收入多", weekly, 1000, 5000, 8000, 9, 9, []string{"比收入多 NT$4,000", "支出比收入多"}, []string{"少花", "多了"}},
		{"週報差不多", weekly, 0, 5000, 5100, 9, 9, []string{"差不多"}, []string{"少", "多了"}},
		{"週報沒得比", weekly, 0, 5000, 0, 9, 0, []string{"起點"}, []string{"少", "多"}},
		{"月報有剩", monthly, 50000, 40000, 41000, 9, 9, []string{"留下了 NT$10,000", "留下 NT$10,000"}, []string{"少", "多一些"}},
		{"月報有剩而且花得少", monthly, 50000, 40000, 60000, 9, 9, []string{"月少"}, []string{"多"}},
		{"月報花得比收入多", monthly, 50000, 60000, 41000, 9, 9, []string{"比收入多 NT$10,000", "支出比收入多"}, []string{"留下", "多了"}},
		{"月報花得比收入多，但是比上個月少", monthly, 45000, 50000, 60000, 9, 9, []string{"比收入多 NT$5,000", "支出比收入多"}, []string{"留下", "多了"}},
		{"月報沒有收入也沒得比", monthly, 0, 60000, 0, 9, 0, []string{"只看到支出"}, []string{"留下", "可能", "比"}},
		{"月報沒有收入，花得多", monthly, 0, 60000, 41000, 9, 9, []string{"月多花了 NT$19,000", "花得比較多"}, []string{"留下", "可能", "少"}},
		{"月報沒有收入，花得少", monthly, 0, 41000, 60000, 9, 9, []string{"月少花了 NT$19,000", "月少。"}, []string{"留下", "可能", "多"}},
		{"月報沒有收入，差不多", monthly, 0, 41000, 41000, 9, 9, []string{"差不多"}, []string{"留下", "可能", "多花", "少"}},
		{"月報打平", monthly, 60000, 60000, 41000, 9, 9, []string{"打平"}, []string{"留下"}},
	} {
		seen := map[string]bool{}
		for i := range 12 {
			at := taipei(2026, 1, 10, 9).AddDate(0, 0, i)
			switch c.freq {
			case weekly:
				at = taipei(2026, 1, 5, 9).AddDate(0, 0, 7*i)
			case monthly:
				at = taipei(2026, time.Month(i+1), 1, 9)
			}
			r := say(t, c.freq, at, c.income, c.expense, c.before, c.count, c.countBefore)
			lead, mood := r.opening()
			text := lead + mood
			if !strings.HasSuffix(lead, "。") || !strings.HasSuffix(mood, "。") || strings.Contains(text, "\n") {
				t.Errorf("%s 的開場不完整：%q %q", c.name, lead, mood)
			}
			if !contains(text, c.any) || contains(text, c.never) {
				t.Errorf("%s 說了「%s」", c.name, text)
			}
			if end := r.closing(); !strings.HasSuffix(end, "。") || contains(end, []string{"NT$", "！"}) {
				t.Errorf("%s 的收尾是「%s」", c.name, end)
			}
			if again, _ := r.opening(); again != lead {
				t.Errorf("%s 同一期產生兩次不一樣", c.name)
			}
			seen[strings.Trim(text, "0123456789 月")] = true
		}
		if c.freq == daily && c.countBefore > 0 && len(seen) < 2 {
			t.Errorf("%s 每天都是同一句", c.name)
		}
	}
}

// 說了「下次就有得比」，下一封就真的要能比。
func TestFirstWeekPromisesOnlyWhatIsTrue(t *testing.T) {
	now := taipei(2026, 12, 23, 9)
	for first, promise := range map[string]bool{"2026-12-01": true, "2026-12-16": true, "2026-12-17": false, "2026-12-22": false} {
		r := say(t, weekly, now, 0, 5000, 0, 9, 0)
		r.totals.FirstDate = first
		next := say(t, weekly, now.AddDate(0, 0, 7), 0, 5000, 5000, 9, 9)
		next.totals.FirstDate = first
		if said := strings.Contains(r.openingText(), "下次就有得比"); said != promise || said != next.comparable() {
			t.Errorf("從 %s 開始記帳：說了「%s」，下一封能不能比：%v", first, r.openingText(), next.comparable())
		}
	}
}

// 最大的一塊是「未分類」或「其他」時，不能說知道錢去了哪裡。
func TestVagueCategoryIsNotAnAnswer(t *testing.T) {
	for name, known := range map[string]bool{"飲食": true, "未分類": false, "其他": false} {
		said := false
		for i := range 4 {
			r := say(t, weekly, taipei(2026, 1, 5, 9).AddDate(0, 0, 7*i), 0, 8000, 5000, 9, 9)
			r.categories = []topCategory{{Name: name, Total: 8000}}
			text := r.openingText()
			said = said || strings.Contains(text, name) && strings.Contains(text, "知道錢去了哪裡")
			if !contains(text, []string{"多花了 NT$3,000", "花得比較多"}) {
				t.Errorf("%s：%s", name, text)
			}
		}
		if said != known {
			t.Errorf("最大一塊是%s時，說知道錢去了哪裡：%v", name, said)
		}
	}
}

func contains(text string, words []string) bool {
	for _, w := range words {
		if strings.Contains(text, w) {
			return true
		}
	}
	return false
}

// 主旨和預覽文字會出現在鎖定畫面，不能有金額、商店或分類。
func TestLockScreenShowsNoAmounts(t *testing.T) {
	for _, s := range samples() {
		r, mail := s.build(t)
		for _, text := range []string{mail.Subject, r.preheader()} {
			if contains(text, []string{"NT$", "飲食", "居住", "房租", "牛肉麵", ","}) {
				t.Errorf("%s 露出內容：%s", s.name, text)
			}
		}
	}
}

func TestFinds(t *testing.T) {
	at := taipei(2026, 12, 1, 9)
	month := func(income, expense float64, months ...dbq.StatsReportMonthsRow) report {
		r := say(t, monthly, at, income, expense, 0, 5, 5)
		r.months = append(months, dbq.StatsReportMonthsRow{Month: "2026-11", Income: income, Expense: expense})
		return r
	}
	older := []dbq.StatsReportMonthsRow{{Month: "2026-09", Income: 100, Expense: 90}, {Month: "2026-10", Income: 100, Expense: 80}}
	for _, c := range []struct {
		name, want string
		r          report
	}{
		{"留下最多", "第 1 名", month(100, 50, older...)},
		{"花得最少但是沒有收入", "最省", month(0, 50, older...)},
		{"和別的月份一樣就不是第一", "", month(100, 80, older...)},
		{"只有兩個月不比", "", month(100, 50, older[1])},
		{"這個月沒有紀錄", "", func() report { r := month(0, 0, older...); r.months = older; return r }()},
	} {
		if got, _ := c.r.monthRecord(); got != c.want {
			t.Errorf("%s：%q，應為 %q", c.name, got, c.want)
		}
	}

	r := say(t, weekly, taipei(2026, 12, 21, 9), 0, 1000, 5000, 5, 5)
	r.categories = []topCategory{{"其他", "", 0, 4000}, {"飲食", "", 900, 1000}, {"交通", "", 100, 150}, {"購物", "", 100, 220}}
	r.daily = []dbq.StatsReportDailyRow{{Date: "2026-12-14", Expense: 300}, {Date: "2026-12-15", Income: 10}, {Date: "2026-12-16", Expense: 0.4}, {Date: "2026-12-20", Expense: 700}}
	if c, ok := r.biggestDrop(); !ok || c.Name != "購物" { // 飲食少不到兩成，交通不到 100 元，「其他」說不出是什麼
		t.Errorf("少花最多的是 %+v", c)
	}
	if quiet := r.quietDays(); strings.Join(quiet, " ") != "2026-12-15 2026-12-16 2026-12-17 2026-12-18 2026-12-19" { // 只有收入、不到 1 元都算沒有支出
		t.Errorf("沒有支出的日子是 %v", quiet)
	}
	finds := r.finds()
	if len(finds) != mostFinds || finds[0].Big != "5 天" || finds[2] != (find{"週日", "花得最多，NT$700，佔這 7 天的 70%。"}) {
		t.Errorf("小發現是 %+v", finds)
	}
	r.totals.FirstDate = "2026-12-17" // 之前還沒開始記帳，不能說那幾天沒有花錢
	if quiet := r.quietDays(); strings.Join(quiet, " ") != "2026-12-17 2026-12-18 2026-12-19" {
		t.Errorf("開始記帳以後沒有支出的日子是 %v", quiet)
	}
	if empty := say(t, weekly, at, 0, 0, 100, 0, 3); len(empty.finds()) != 0 || empty.page(Reader{}, "").Amount != "" {
		t.Error("沒有紀錄時不該有小發現或主數字")
	}
}

// 月報可以在月底才寄，那時候這個月不是重新開始，「這個月」也不是信裡說的那個月。
func TestMonthlyWordsFitAnySendDay(t *testing.T) {
	for month := range 12 {
		for _, day := range []int{1, 15, 28} {
			for _, expense := range []float64{20000, 30000, 40000, 60000} {
				r := say(t, monthly, taipei(2026, time.Month(month+1), day, 9), 50000, expense, 30000, 9, 9)
				lead, mood := r.opening()
				if text := lead + mood + r.closing(); contains(text, []string{"重新開始", "這個月", r.names().this + "重", monthName(r.today)[:1] + " 月重"}) {
					t.Errorf("%s 寄出的信說「%s」", r.today, text)
				}
			}
		}
	}
}

func TestPercent(t *testing.T) {
	for share, want := range map[float64]string{0.0001: "", 0.0049: "", 0.005: "（1%）", 0.4: "（40%）", 1: "（100%）", 1.01: ""} {
		if got := percent(share); got != want {
			t.Errorf("%v 寫成 %q，應為 %q", share, got, want)
		}
	}
}

func TestGreeting(t *testing.T) {
	for hour, want := range map[int]string{0: "晚安", 4: "晚安", 5: "早安", 10: "早安", 11: "午安", 17: "午安", 18: "晚安", 23: "晚安"} {
		if got := say(t, daily, taipei(2026, 12, 23, hour), 0, 1, 1, 1, 1).greeting("小航"); got != "小航，"+want {
			t.Errorf("%d 點是 %s", hour, got)
		}
	}
	r := say(t, daily, taipei(2026, 12, 23, 9), 0, 1, 1, 1, 1)
	for to, want := range map[Reader]string{{Name: " ", Address: "pilot@example.com"}: "pilot，早安", {}: "你好，早安"} {
		if got := r.page(to, "").Greeting; got != want {
			t.Errorf("%+v 是 %s", to, got)
		}
	}
}

// 日報在 UTC+12 以東拿不到前一天，見 newCalendar，不能拿自己和自己比。
func TestNoComparisonWithItself(t *testing.T) {
	c, err := newCalendar(daily, "Pacific/Kiritimati", time.UnixMilli(1_798_000_000_000))
	if err != nil {
		t.Fatal(err)
	}
	r, err := assemble(c, figures{totals: dbq.StatsReportTotalsRow{PeriodExpense: 100, CompareExpense: 100}, count: 1, before: 1})
	if err != nil {
		t.Fatal(err)
	}
	if c.compare != c.period || r.trend() != noTrend || r.page(Reader{}, "").Change != "" {
		t.Errorf("%+v 比出了 %q", c, r.page(Reader{}, "").Change)
	}
}

func TestAmounts(t *testing.T) {
	for v, want := range map[float64][3]string{
		0: {"NT$0", "0", "0"}, -0.4: {"NT$0", "0", "0"}, 1280: {"NT$1,280", "1,280", "1,280"}, -40: {"−NT$40", "−40", "−40"}, 9999.6: {"NT$10,000", "10,000", "1萬"},
		12680: {"NT$12,680", "12,680", "1.3萬"}, -33733: {"−NT$33,733", "−33,733", "−3.4萬"}, 1234567: {"NT$1,234,567", "1,234,567", "123萬"}, 2.5e8: {"NT$250,000,000", "250,000,000", "2.5億"},
	} {
		if got := [3]string{nt(v), digits(v), brief(v)}; got != want {
			t.Errorf("%v 寫成 %q，應為 %q", v, got, want)
		}
	}
	for _, c := range []struct {
		v              float64
		currency, want string
	}{{1100, "USD", "US$1,100.00"}, {-12.345, "USD", "−US$12.35"}, {1200.4, "JPY", "¥1,200"}, {-0.001, "USD", "US$0.00"}, {15000, "TWD", "NT$15,000"}} {
		if got := inCurrency(c.v, c.currency); got != c.want {
			t.Errorf("%v %s 寫成 %q，應為 %q", c.v, c.currency, got, c.want)
		}
	}
}

// 深淺依排名，最高的那天一定最深。規則和網站的月曆相同，見 lib/chartScale.ts 的 rankLevels。
func TestHeatLevels(t *testing.T) {
	got := heatLevels(map[string]float64{"a": 0, "b": 10, "c": 20, "d": 20, "e": 30, "f": 90000})
	for date, want := range map[string]int{"a": 0, "b": 1, "c": 2, "d": 2, "e": 4, "f": 5} {
		if got[date] != want {
			t.Errorf("%s 是第 %d 級，應為 %d", date, got[date], want)
		}
	}
	if same := heatLevels(map[string]float64{"a": 5, "b": 5}); same["a"] != 3 || same["b"] != 3 {
		t.Errorf("每天都一樣時是 %v", same)
	}
}
