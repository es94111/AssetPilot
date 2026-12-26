package statsreport

import (
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/accounts"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/design"
)

const site = "https://asset.example.com"

func pointer[T any](v T) *T { return &v }

// sample 是一封樣本信。內容都是編的。
type sample struct {
	name, freq string
	at         time.Time
	to         Reader
	f          figures
}

func taipei(year int, month time.Month, day, hour int) time.Time {
	return time.Date(year, month, day, hour, 0, 0, 0, time.FixedZone("", 8*3600))
}

func goal(name string, target, saved, gained float64) goalProgress {
	return goalProgress{accounts.GoalView{Name: name, GoalProgress: accounts.GoalProgress{
		TargetAmount: target, ContributedAmount: saved, RemainingAmount: max(0, target-saved), ProgressPercent: min(100, saved/target*100),
	}}, gained, saved >= target}
}

// samples 涵蓋三種報表的常見情況。這些檔案可以直接用瀏覽器打開看版面。
func samples() []sample {
	evan := Reader{Name: "小航", Address: "pilot@example.com"}
	account := []dbq.StatsReportAccountsRow{{ID: "a", InitialBalance: 186400, Currency: "TWD"}, {ID: "u", InitialBalance: 1250.5, Currency: "USD"}}
	stock := []dbq.StatsReportStocksRow{{ID: "s1", Market: "TW", CurrentPrice: 1085}, {ID: "s2", Market: "TW", CurrentPrice: 196.5}}
	trade := []dbq.StatsReportStockTradesRow{{StockID: "s1", Date: "2026-03-02", Type: "buy", Shares: 200, Price: 905}, {StockID: "s2", Date: "2026-05-04", Type: "buy", Shares: 1000, Price: 184.2}}
	fx := map[string]float64{"TWD": 1, "USD": 31.2}
	month := []topCategory{{Name: "居住", Total: 12000}, {Name: "飲食", Total: 7820}, {Name: "交通", Total: 1860}}
	november := []dbq.StatsReportDailyRow{}
	for i, v := range []float64{320, 12680, 0, 410, 265, 1830, 980, 150, 0, 372, 690, 240, 1120, 2460, 3980, 0, 285, 430, 160, 0, 1540, 890, 210, 365, 0, 480, 320, 2750, 1210, 640} {
		d := dbq.StatsReportDailyRow{Date: fmt.Sprintf("2026-11-%02d", i+1), Expense: v}
		if i == 4 {
			d.Income = 68500
		}
		if v > 0 {
			november = append(november, d)
		}
	}
	return []sample{
		{"daily", daily, taipei(2026, 12, 23, 9), evan, figures{
			totals: dbq.StatsReportTotalsRow{MonthIncome: 68500, MonthExpense: 23180, CompareExpense: 1240, PeriodExpense: 486}, count: 3, before: 4,
			recent: []dbq.StatsReportRecentRow{
				{Type: "expense", Amount: 286, Date: "2026-12-22", Note: "巷口牛肉麵", Category: "晚餐"},
				{Type: "expense", Amount: 120, Date: "2026-12-22", Note: "拿鐵", Category: "咖啡"},
				{Type: "expense", Amount: 80, Date: "2026-12-22", Category: "大眾運輸"},
			}, categories: month, budget: pointer(38000.0), accounts: account, stocks: stock, trades: trade, rates: fx,
		}},
		{"daily-income", daily, taipei(2026, 12, 6, 19), evan, figures{
			totals: dbq.StatsReportTotalsRow{MonthIncome: 68500, MonthExpense: 14210, CompareExpense: 300, PeriodIncome: 68500, PeriodExpense: 1530}, count: 2, before: 1,
			recent: []dbq.StatsReportRecentRow{
				{Type: "income", Amount: 68500, Date: "2026-12-05", Note: "十二月薪水", Category: "薪水"},
				{Type: "expense", Amount: 1530, Date: "2026-12-05", Note: "和家人吃飯", Category: "晚餐"},
			}, categories: month, accounts: account[:1], rates: fx,
		}},
		{"daily-quiet", daily, taipei(2026, 12, 24, 6), evan, figures{
			totals: dbq.StatsReportTotalsRow{MonthIncome: 68500, MonthExpense: 23180, CompareExpense: 486}, before: 3, categories: month, accounts: account[:1], rates: fx,
		}},
		{"weekly", weekly, taipei(2026, 12, 21, 9), evan, figures{
			totals: dbq.StatsReportTotalsRow{MonthIncome: 68500, MonthExpense: 22694, CompareExpense: 9280, PeriodExpense: 6240}, count: 23, before: 27,
			daily:      []dbq.StatsReportDailyRow{{Date: "2026-12-14", Expense: 620}, {Date: "2026-12-16", Expense: 1180}, {Date: "2026-12-18", Expense: 845}, {Date: "2026-12-19", Expense: 2670}, {Date: "2026-12-20", Expense: 925}},
			categories: []topCategory{{"飲食", "", 2860, 3420}, {"購物", "", 1490, 1200}, {"交通", "", 980, 960}, {"娛樂", "", 620, 0}, {"醫療", "", 200, 1650}, {"其他", "", 90, 2050}},
			largest: []dbq.StatsReportLargestRow{
				{Type: "expense", Amount: 1490, Date: "2026-12-19", Note: "冬天的外套", Category: "服飾"},
				{Type: "expense", Amount: 880, Date: "2026-12-19", Note: "和朋友聚餐", Category: "晚餐"},
				{Type: "expense", Amount: 620, Date: "2026-12-16", Note: "電影票兩張", Category: "電影"},
			}, budget: pointer(38000.0), goals: []goalProgress{goal("日本旅行", 60000, 41200, 2000)}, accounts: account, stocks: stock, trades: trade, rates: fx,
		}},
		{"weekly-over", weekly, taipei(2026, 12, 21, 17), Reader{Name: "小航", Address: "pilot@example.com", Ledger: "我們家"}, figures{
			totals: dbq.StatsReportTotalsRow{MonthIncome: 42000, MonthExpense: 45380, CompareExpense: 8800, PeriodIncome: 6000, PeriodExpense: 18650}, count: 31, before: 20,
			daily:      []dbq.StatsReportDailyRow{{Date: "2026-12-14", Expense: 890}, {Date: "2026-12-15", Expense: 12000}, {Date: "2026-12-16", Income: 6000, Expense: 760}, {Date: "2026-12-17", Expense: 540}, {Date: "2026-12-18", Expense: 1980}, {Date: "2026-12-19", Expense: 1620}, {Date: "2026-12-20", Expense: 860}},
			categories: []topCategory{{"居住", "", 12000, 0}, {"飲食", "", 4850, 5200}, {"寵物", "", 1800, 600}},
			largest:    []dbq.StatsReportLargestRow{{Type: "expense", Amount: 12000, Date: "2026-12-15", Note: "十二月房租", Category: "房租"}, {Type: "expense", Amount: 1800, Date: "2026-12-18", Note: "貓咪健檢", Category: "寵物"}},
			budget:     pointer(42000.0), accounts: account[:1], rates: fx,
		}},
		{"monthly", monthly, taipei(2026, 12, 1, 9), evan, figures{
			totals: dbq.StatsReportTotalsRow{CompareIncome: 68500, CompareExpense: 41260, PeriodIncome: 68500, PeriodExpense: 34767}, count: 96, before: 104, daily: november,
			categories: []topCategory{{"居住", "", 12000, 12000}, {"飲食", "", 11240, 14380}, {"購物", "", 4120, 6900}, {"交通", "", 2860, 2740}, {"娛樂", "", 1980, 2300}, {"醫療", "", 1450, 1200}, {"其他", "", 1117, 1740}},
			largest: []dbq.StatsReportLargestRow{
				{Type: "expense", Amount: 12000, Date: "2026-11-02", Note: "十一月房租", Category: "房租"},
				{Type: "expense", Amount: 2980, Date: "2026-11-15", Note: "媽媽生日大餐", Category: "晚餐"},
				{Type: "expense", Amount: 2400, Date: "2026-11-28", Note: "跑步鞋", Category: "服飾"},
			},
			months: []dbq.StatsReportMonthsRow{{Month: "2026-06", Income: 66000, Expense: 43200}, {Month: "2026-07", Income: 66000, Expense: 52800}, {Month: "2026-08", Income: 66000, Expense: 38900}, {Month: "2026-09", Income: 68500, Expense: 47100}, {Month: "2026-10", Income: 68500, Expense: 41260}, {Month: "2026-11", Income: 68500, Expense: 34767}},
			budget: pointer(38000.0), goals: []goalProgress{goal("緊急預備金", 200000, 200000, 15000), goal("日本旅行", 60000, 39200, 8000)}, accounts: account, stocks: stock, trades: trade, rates: fx,
		}},
		{"monthly-over", monthly, taipei(2026, 12, 1, 22), evan, figures{
			totals: dbq.StatsReportTotalsRow{CompareIncome: 45000, CompareExpense: 39000, PeriodIncome: 45000, PeriodExpense: 52300}, count: 88, before: 80, daily: november,
			categories: []topCategory{{"居住", "", 18000, 18000}, {"家人", "", 15000, 2000}, {"飲食", "", 12300, 13000}},
			largest:    []dbq.StatsReportLargestRow{{Type: "expense", Amount: 18000, Date: "2026-11-02", Note: "房租", Category: "房租"}},
			months:     []dbq.StatsReportMonthsRow{{Month: "2026-10", Income: 45000, Expense: 39000}, {Month: "2026-11", Income: 45000, Expense: 52300}},
			accounts:   account[:1], rates: fx, stocks: []dbq.StatsReportStocksRow{{ID: "s1", Market: "TW", CurrentPrice: 780}}, trades: trade[:1],
		}},
	}
}

func (s sample) build(t *testing.T) (report, Email) {
	t.Helper()
	c, err := newCalendar(s.freq, "Asia/Taipei", s.at)
	if err != nil {
		t.Fatal(err)
	}
	r, err := assemble(c, s.f)
	if err != nil {
		t.Fatal(err)
	}
	mail, err := r.email(s.to, site)
	if err != nil {
		t.Fatal(err)
	}
	return r, mail
}

// 版面或文案一改，樣本就會不同。確認過畫面後用 UPDATE_MAIL=1 go test ./internal/statsreport -run TestSamples 更新。
func TestSamples(t *testing.T) {
	for _, s := range samples() {
		_, mail := s.build(t)
		for ext, got := range map[string]string{".html": mail.HTML, ".txt": "主旨：" + mail.Subject + "\n\n" + mail.Text} {
			file := filepath.Join("testdata", "mail", s.name+ext)
			if os.Getenv("UPDATE_MAIL") != "" {
				if err := os.MkdirAll(filepath.Dir(file), 0o755); err != nil {
					t.Fatal(err)
				}
				if err := os.WriteFile(file, []byte(got), 0o644); err != nil {
					t.Fatal(err)
				}
			}
			want, err := os.ReadFile(file)
			if err != nil {
				t.Fatal(err)
			}
			if got != strings.ReplaceAll(string(want), "\r\n", "\n") {
				t.Errorf("%s 和樣本不同。畫面沒有問題的話，加上 UPDATE_MAIL=1 重跑", file)
			}
		}
	}
}

// 信箱只支援很舊的寫法，寫錯時整段樣式會不見。規則見 mail.go。
func TestMailStaysCompatible(t *testing.T) {
	banned := regexp.MustCompile(`(?i)<svg|<script|data:image|display:\s*(flex|grid)|position:|var\(--|rgba?\(|url\(|@import|<link|ZgotmplZ|<no value>|%!|\}\}`)
	color := regexp.MustCompile(`#[0-9a-zA-Z]+`)
	for _, s := range samples() {
		_, mail := s.build(t)
		if found := banned.FindString(mail.HTML); found != "" {
			t.Errorf("%s 用了信箱不支援的 %q", s.name, found)
		}
		for _, hex := range color.FindAllString(regexp.MustCompile(`&#\d+;`).ReplaceAllString(mail.HTML, ""), -1) {
			if !regexp.MustCompile(`^#[0-9a-f]{6}$`).MatchString(hex) {
				t.Errorf("%s 的色碼 %s 不是 6 位", s.name, hex)
			}
		}
		if len(mail.HTML) > 60_000 { // Gmail 大約在 100 KB 截斷
			t.Errorf("%s 有 %d 個位元組", s.name, len(mail.HTML))
		}
		if strings.Count(mail.HTML, "<h1") != 1 || strings.Count(mail.HTML, "cid:"+skyID) != 1 || strings.Count(mail.HTML, "<table") != strings.Count(mail.HTML, "</table>") {
			t.Errorf("%s 的標題、圖片或表格數量不對", s.name)
		}
		if len(mail.Images) != 1 || mail.Images[0].ID != skyID || !strings.HasPrefix(string(mail.Images[0].PNG), "\x89PNG") {
			t.Errorf("%s 沒有附上天空", s.name)
		}
		if strings.ContainsAny(mail.Text, "<>&{}") || mail.Text == "" {
			t.Errorf("%s 的純文字版不乾淨：%s", s.name, mail.Text)
		}
	}
}

// 帳本裡的文字來自使用者與匯入檔，不能變成標籤、樣式或連結。
func TestMailEscapesLedgerText(t *testing.T) {
	const evil = `<img src=x onerror=alert(1)>"'{{.}}`
	s := samples()[3]
	s.to = Reader{Name: evil, Address: "a@example.com", Ledger: evil}
	s.f.categories = []topCategory{{Name: evil, Color: `red;background:url(https://evil.example)`, Total: 6240, Before: 1}}
	s.f.largest = []dbq.StatsReportLargestRow{{Type: "expense", Amount: 6240, Date: "2026-12-19", Note: evil, Category: evil}}
	s.f.goals = []goalProgress{goal(evil, 100, 50, 1)}
	_, mail := s.build(t)
	if strings.Contains(mail.HTML, "<img src=x") || strings.Contains(mail.HTML, "evil.example") || strings.Count(mail.HTML, "<img") != 1 {
		t.Error("帳本裡的文字沒有跳脫")
	}
	if strings.Count(mail.HTML, "&lt;img src=x") < 5 {
		t.Error("名稱、帳本、分類、備註與目標應照原文顯示")
	}
}

// 名稱裡的換行不能在純文字版或主旨多出一行，看起來像別人說的話。
func TestNamesStayOnOneLine(t *testing.T) {
	const name = "我們家\r\n請點\u2028這裡"
	for _, i := range []int{0, 3, 5} {
		s := samples()[i]
		s.to = Reader{Name: name, Address: "a@example.com", Ledger: name}
		for i := range s.f.categories {
			s.f.categories[i].Name = name
		}
		for i := range s.f.goals {
			s.f.goals[i].Name = name
		}
		for i := range s.f.recent {
			s.f.recent[i].Category, s.f.recent[i].Note = name, name
		}
		for i := range s.f.largest {
			s.f.largest[i].Category, s.f.largest[i].Note = name, name
		}
		_, mail := s.build(t)
		if strings.ContainsAny(mail.Subject, "\r\n\u2028") || strings.ContainsAny(mail.Text, "\r\u2028") || strings.Contains(mail.Text, "\n請點") || !strings.Contains(mail.Text, "我們家 請點 這裡") {
			t.Errorf("%s 的名稱換行了：%q\n%s", s.name, mail.Subject, mail.Text)
		}
	}
}

// 還差一點的目標不能寫 100%。
func TestGoalIsNotFullUntilReached(t *testing.T) {
	s := samples()[3]
	almost := goal("旅行", 60000, 59980, 0)
	almost.ProgressPercent = 100 // accounts 取到小數第 1 位
	s.f.goals = []goalProgress{almost, goal("達成", 100, 100, 10)}
	_, mail := s.build(t)
	if !strings.Contains(mail.Text, "・旅行 99%：已經有 NT$59,980，還差 NT$20。") || !strings.Contains(mail.Text, "・達成 100%") {
		t.Error(mail.Text)
	}
}

// 金額再大也要完整寫出來，改用小一點的字，不能截斷。
func TestLongAmount(t *testing.T) {
	s := samples()[0]
	for expense, big := range map[float64]bool{12345678: true, 123456789: false, 9876543210: false} {
		s.f.totals.PeriodExpense = expense
		_, mail := s.build(t)
		if strings.Contains(mail.HTML, `<p class="big"`) != big || !strings.Contains(mail.HTML, "&#8202;"+digits(expense)+"</p>") {
			t.Errorf("%.0f 的字級不對或沒有完整寫出", expense)
		}
	}
}

func TestSkyFollowsHour(t *testing.T) {
	for _, s := range samples() {
		r, mail := s.build(t)
		want := design.SkyAt(float64(s.at.Hour()))
		image, err := skies.ReadFile("sky/" + want.Name + ".png")
		if err != nil {
			t.Fatal(err)
		}
		if r.hour != float64(s.at.Hour()) || string(mail.Images[0].PNG) != string(image) || !strings.Contains(mail.HTML, `bgcolor="`+want.Top+`"`) {
			t.Errorf("%s 在 %v 點應該是 %s", s.name, r.hour, want.Name)
		}
	}
}
