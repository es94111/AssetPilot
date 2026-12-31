package dashboard

import (
	"cmp"
	"context"
	"fmt"
	"math"
	"net/http"
	"slices"
	"strconv"
	"time"

	"github.com/cockroachdb/apd/v3"
	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/invoices"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/networth"
	"github.com/es94111/AssetPilot/server/internal/recurring"
	"github.com/es94111/AssetPilot/server/internal/reports"
	"github.com/es94111/AssetPilot/server/internal/transactions"
	"github.com/es94111/AssetPilot/server/internal/usersettings"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

const (
	homeRecent   = 5
	upcomingDays = 7
	noCategory   = "__uncategorized__" // reports 給沒有分類的識別碼
)

// homePayload 是新首頁一次要用到的資料，金額都是台幣。
type homePayload struct {
	Today       string  `json:"today"`
	Hour        float64 `json:"hour"` // 帳本時區現在幾點，14.53 是下午 2 點 32 分左右
	YearMonth   string  `json:"yearMonth"`
	Current     bool    `json:"current"`
	Started     bool    `json:"started"` // 這本帳有沒有記過帳，不管多久以前
	DaysInMonth int     `json:"daysInMonth"`
	DaysLeft    int     `json:"daysLeft"` // 含今天。過去的月份是 0，未來的月份是整個月
	Income      float64 `json:"income"`
	Expense     float64 `json:"expense"`
	Net         float64 `json:"net"`
	// ExpenseAfterToday 是 Expense 裡日期在今天以後的部分，Daily 沒有列出這些。
	ExpenseAfterToday float64                 `json:"expenseAfterToday"`
	Budget            *homeBudget             `json:"budget"`
	Previous          *homePrevious           `json:"previous"` // 未來的月份沒有可以比較的，是 null
	Daily             []float64               `json:"daily"`
	PreviousDaily     []float64               `json:"previousDaily"`
	Categories        []homeCategory          `json:"categories"`
	IncomeCategories  []homeCategory          `json:"incomeCategories"`
	Recent            []map[string]any        `json:"recent"`
	Upcoming          homeUpcoming            `json:"upcoming"`
	NetWorth          homeWorth               `json:"netWorth"`
	Todo              homeTodo                `json:"todo"`
	Start             *homeStart              `json:"start"` // 最上面的引導卡，沒有就是 null
	Layout            usersettings.HomeLayout `json:"layout"`
}

type homeBudget struct {
	Total     float64  `json:"total"`
	FixedLeft float64  `json:"fixedLeft"` // 到月底以前還沒入帳的固定支出
	Left      float64  `json:"left"`
	PerDay    *float64 `json:"perDay"`
}

type homePrevious struct {
	Through string  `json:"through"`
	Income  float64 `json:"income"`
	Expense float64 `json:"expense"`
}

type homeCategory struct {
	CategoryID *string `json:"categoryId"`
	Name       string  `json:"name"`
	Color      string  `json:"color"`
	Amount     float64 `json:"amount"`
	Previous   float64 `json:"previous"`
}

type homeUpcoming struct {
	Days    int            `json:"days"`
	Expense float64        `json:"expense"`
	Income  float64        `json:"income"`
	Items   []upcomingItem `json:"items"`
}

type upcomingItem struct {
	ID          string  `json:"id"` // 固定收支的識別碼，每天入帳的會重複出現
	Kind        string  `json:"kind"`
	Date        string  `json:"date"`
	DaysAway    int     `json:"daysAway"`
	Title       string  `json:"title"`
	Type        string  `json:"type"`
	Amount      float64 `json:"amount"`
	AccountName *string `json:"accountName"`
}

type homeWorth struct {
	networth.Worth
	UnpricedStocks int      `json:"unpricedStocks"`
	MissingRates   []string `json:"missingRates"`
}

type homeTodo struct {
	Invoices      int64      `json:"invoices"`      // 等使用者決定的發票，不含不處理與全額折抵
	Uncategorized int64      `json:"uncategorized"` // 這個月沒有分類的收支
	Recurring     int        `json:"recurring"`     // 因為分類或帳戶不能用而停下來的固定收支
	Shortfall     *shortfall `json:"shortfall"`
}

// shortfall 是 30 天內銀行餘額第一次變成負數的那一天，和儀表板的現金預測相同。
type shortfall struct {
	Date    string  `json:"date"`
	Balance float64 `json:"balance"`
}

func (h handlers) home(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	month := r.URL.Query().Get("yearMonth")
	if !yearMonth.MatchString(month) { // 和 /api/dashboard 相同，看不懂的月份當成沒有指定
		month = ""
	}
	now := h.d.Now()
	var out homePayload
	if err := h.d.Store.ReadSnapshot(r.Context(), func(tx pgx.Tx) error {
		var err error
		if out, err = loadHome(r.Context(), tx, now, id, month); err != nil {
			return err
		}
		out.Layout, err = usersettings.LoadHome(r, tx, id.ActorID)
		return err
	}); err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, out)
}

// loadHome 計算首頁，不含版面。所有資料都屬於帳本，包括股票：總資產要和同一本帳的帳戶頁、持股頁相同。
func loadHome(ctx context.Context, tx pgx.Tx, now time.Time, id auth.Identity, month string) (homePayload, error) {
	loc, err := usertime.Location(id.Timezone)
	if err != nil {
		return homePayload{}, err
	}
	at := now.In(loc)
	today := at.Format(time.DateOnly)
	month = cmp.Or(month, today[:7])
	last := reports.LastDate(month)
	out := homePayload{
		// 無條件捨去，23:59:59 才不會變成 24。
		Today: today, Hour: math.Floor(float64(at.Hour()*3600+at.Minute()*60+at.Second())/36) / 100,
		YearMonth: month, Current: month == today[:7], DaysInMonth: dayOf(last),
	}
	switch {
	case out.Current:
		out.DaysLeft = out.DaysInMonth - at.Day() + 1
	case month > today[:7]:
		out.DaysLeft = out.DaysInMonth
	}
	totals, err := reports.LoadIncomeExpense(ctx, tx, now, id.OwnerID, month+"-01", last, id.Timezone)
	if err != nil {
		return homePayload{}, err
	}
	out.Income, out.Expense, out.Net = totals.Income.Total, totals.Expense.Total, totals.NetTotal
	out.Daily = daily(month, min(last, today), func(date string) float64 { v, _ := totals.Expense.DailyMap.Get(date); return v })
	for date, v := range totals.Expense.DailyMap.All() {
		if date > today {
			out.ExpenseAfterToday += v
		}
	}
	out.ExpenseAfterToday = money.Round2(out.ExpenseAfterToday)

	var before reports.Period
	if before, err = out.compare(ctx, tx, id.OwnerID); err != nil {
		return homePayload{}, err
	}
	if out.Categories, err = homeCategories("expense", totals.Expense.CategoryBreakdown, before); err != nil {
		return homePayload{}, err
	}
	if out.IncomeCategories, err = homeCategories("income", totals.Income.CategoryBreakdown, before); err != nil {
		return homePayload{}, err
	}
	if out.Recent, err = transactions.Recent(ctx, tx, id.OwnerID, month, homeRecent); err != nil {
		return homePayload{}, err
	}
	if out.Started, err = dbq.New(tx).HomeStarted(ctx, id.OwnerID); err != nil {
		return homePayload{}, err
	}
	schedules, stopped, err := homeSchedules(ctx, tx, id.OwnerID)
	if err != nil {
		return homePayload{}, err
	}
	if out.Budget, err = out.budget(ctx, tx, id.OwnerID, schedules); err != nil {
		return homePayload{}, err
	}
	if out.Start, err = out.start(ctx, tx, id); err != nil {
		return homePayload{}, err
	}
	out.Upcoming = comingUp(today, schedules)
	book, err := networth.Load(ctx, tx, id.OwnerID)
	if err != nil {
		return homePayload{}, err
	}
	current, err := book.Totals([]string{networth.Latest}, nil)
	if err != nil {
		return homePayload{}, err
	}
	out.NetWorth = homeWorth{current[0], current[0].Unpriced, slices.Concat([]string{}, current[0].MissingRates)}
	out.Todo, err = loadTodo(ctx, tx, id, month, today)
	out.Todo.Recurring = stopped
	return out, err
}

func dayOf(date string) int {
	n, _ := strconv.Atoi(date[8:])
	return n
}

// daily 列出 month 從 1 日到 through 每天的金額。through 比 1 日還早時是空清單。
func daily(month, through string, amount func(date string) float64) []float64 {
	out := []float64{}
	for d := 1; d <= 31; d++ {
		date := fmt.Sprintf("%s-%02d", month, d)
		if date > through {
			break
		}
		out = append(out, amount(date))
	}
	return out
}

// compare 填入上個月的數字，並回傳同一段期間的收支。未來的月份沒有上期。
func (p *homePayload) compare(ctx context.Context, tx pgx.Tx, ownerID string) (reports.Period, error) {
	p.PreviousDaily = []float64{}
	w := comparisonWindow(p.YearMonth, p.Today)
	if w == nil {
		return reports.Period{}, nil
	}
	before, err := reports.LoadPeriod(ctx, tx, ownerID, w.PreviousStart, w.PreviousEnd)
	if err != nil {
		return reports.Period{}, err
	}
	p.Previous = &homePrevious{Through: w.PreviousEnd}
	if p.Previous.Income, p.Previous.Expense, _, err = before.Amounts(); err != nil {
		return reports.Period{}, err
	}
	month := w.PreviousStart[:7]
	end := reports.LastDate(month)
	rows, err := dbq.New(tx).HomeDailyExpense(ctx, dbq.HomeDailyExpenseParams{UserID: ownerID, FromDate: w.PreviousStart, ToDate: end})
	if err != nil {
		return reports.Period{}, err
	}
	days := make(map[string]float64, len(rows))
	for _, r := range rows {
		days[r.Date] = r.Total
	}
	p.PreviousDaily = daily(month, end, func(date string) float64 { return days[date] })
	return before, nil
}

// homeCategories 把報表的分類加總到父分類，順序和報表相同，由大到小。before 是上期同一段期間。
func homeCategories(kind string, nodes []reports.CategoryNode, before reports.Period) ([]homeCategory, error) {
	c := apd.MakeErrDecimal(money.Default)
	sums, previous := map[string]*apd.Decimal{}, map[string]*apd.Decimal{}
	add := func(to map[string]*apd.Decimal, key string, amount any) {
		if to[key] == nil {
			to[key] = new(apd.Decimal)
		}
		c.Add(to[key], to[key], reports.Decimal(amount))
	}
	for _, p := range before.Categories {
		if p.Type == kind {
			add(previous, cmp.Or(deref(p.CategoryID), noCategory), p.Amount)
		}
	}
	var parents []reports.CategoryNode
	for _, n := range nodes {
		if sums[n.ParentID] == nil {
			parents = append(parents, n)
		}
		add(sums, n.ParentID, n.Total)
	}
	if err := c.Err(); err != nil {
		return nil, err
	}
	out := make([]homeCategory, len(parents))
	for i, n := range parents {
		out[i] = homeCategory{Name: n.ParentName, Color: n.ParentColor}
		if n.ParentID != noCategory {
			out[i].CategoryID = &n.ParentID
		}
		var err error
		if out[i].Amount, err = sums[n.ParentID].Float64(); err != nil {
			return nil, err
		}
		if d := previous[n.ParentID]; d != nil {
			if out[i].Previous, err = d.Float64(); err != nil {
				return nil, err
			}
		}
	}
	return out, nil
}

// homeSchedule 是之後會入帳的固定收支，金額是帳上會多出來的數字，包含國外刷卡手續費。
type homeSchedule struct {
	schedule
	title    string
	account  *string
	excluded bool // 不列入統計
}

// homeSchedules 讀出之後真的會入帳的固定收支，stopped 是啟用中但停住的筆數。
func homeSchedules(ctx context.Context, tx pgx.Tx, ownerID string) (out []homeSchedule, stopped int, err error) {
	rows, err := dbq.New(tx).HomeSchedules(ctx, ownerID)
	if err != nil {
		return nil, 0, err
	}
	blocked, err := recurring.Stopped(ctx, tx, ownerID)
	if err != nil {
		return nil, 0, err
	}
	for _, r := range rows {
		if blocked[r.ID] {
			stopped++
			continue
		}
		amount := recurring.InTWD(finite(r.Amount), r.Currency)
		if r.Type == "expense" {
			amount += max(0, money.JSRound(finite(deref(r.FxFee)))) // 入帳時手續費另外記一筆，取整數
		}
		out = append(out, homeSchedule{
			schedule: schedule{
				ID: r.ID, Type: r.Type, Amount: amount, Frequency: r.Frequency, StartDate: deref(r.StartDate),
				LastGenerated: deref(r.LastGenerated), Included: knownFrequency(r.Frequency),
			},
			title: cmp.Or(deref(r.Note), deref(r.CategoryName), "（未命名配方）"), account: r.AccountName, excluded: r.Excluded,
		})
	}
	return out, stopped, nil
}

// budget 計算這個月還能花多少，沒有設定總預算時是 nil。
func (p *homePayload) budget(ctx context.Context, tx pgx.Tx, ownerID string, schedules []homeSchedule) (*homeBudget, error) {
	rows, err := dbq.New(tx).HomeTotalBudget(ctx, dbq.HomeTotalBudgetParams{UserID: ownerID, YearMonth: p.YearMonth})
	if err != nil || len(rows) == 0 {
		return nil, err
	}
	b := &homeBudget{Total: finite(rows[0])}
	if p.DaysLeft > 0 {
		var fixed []schedule
		for _, s := range schedules {
			if s.Type == "expense" && !s.excluded {
				fixed = append(fixed, s.schedule)
			}
		}
		// 從月初算起：今天以前該入帳、還沒補記的也會記在這個月。
		first := p.YearMonth + "-01"
		for _, e := range upcoming(addDays(first, -1), reports.LastDate(p.YearMonth), 31, fixed) {
			b.FixedLeft += e.Amount
		}
	}
	b.FixedLeft = money.Round2(b.FixedLeft)
	b.Left = money.Round2(b.Total - p.Expense - b.FixedLeft)
	if p.DaysLeft > 0 && b.Left >= 0 {
		b.PerDay = new(money.JSRound(b.Left/float64(p.DaysLeft)/10) * 10)
	}
	return b, nil
}

// comingUp 列出今天到 7 天後會入帳的固定收支，依日期排序。今天的通常已經入帳，不會再列。
func comingUp(today string, schedules []homeSchedule) homeUpcoming {
	out := homeUpcoming{Days: upcomingDays, Items: []upcomingItem{}}
	away := map[string]int{}
	for n := range upcomingDays + 1 {
		away[addDays(today, n)] = n
	}
	for _, s := range schedules {
		for _, e := range upcoming(addDays(today, -1), addDays(today, upcomingDays), upcomingDays+1, []schedule{s.schedule}) {
			out.Items = append(out.Items, upcomingItem{e.ScheduleID, "recurring", e.Date, away[e.Date], s.title, e.Type, money.Round2(e.Amount), s.account})
			if e.Type == "income" {
				out.Income += e.Amount
			} else {
				out.Expense += e.Amount
			}
		}
	}
	slices.SortStableFunc(out.Items, func(a, b upcomingItem) int { return cmp.Compare(a.Date, b.Date) })
	out.Income, out.Expense = money.Round2(out.Income), money.Round2(out.Expense)
	return out
}

// loadTodo 統計需要處理的事，固定收支除外。發票是個人的，只有自己的個人帳本才算。
func loadTodo(ctx context.Context, tx pgx.Tx, id auth.Identity, month, today string) (homeTodo, error) {
	var out homeTodo
	q := dbq.New(tx)
	if invoices.CanUsePersonalInvoices(id.OwnerID, id.ActorID, id.Ledger != nil && id.Ledger.Shared) {
		counts, err := q.InvoicesCounts(ctx, id.OwnerID)
		if err != nil {
			return homeTodo{}, err
		}
		out.Invoices = counts.Pending
	}
	uncategorized, err := q.DashboardUncategorized(ctx, dbq.DashboardUncategorizedParams{UserID: id.OwnerID, Month: month})
	if err != nil {
		return homeTodo{}, err
	}
	out.Uncategorized = uncategorized.Count
	bank, err := loadBankStatus(ctx, tx, id.OwnerID, today)
	if err != nil {
		return homeTodo{}, err
	}
	schedules, _, err := loadSchedules(ctx, q, id.OwnerID, bank)
	if err != nil {
		return homeTodo{}, err
	}
	// 名稱的順位只影響同一天事件的先後，不影響餘額。
	if o := cashOutlook(today, forecastDays, bank.forecast, len(bank.accounts), schedules, nil); o.Available && o.FirstShortfallDate != nil {
		out.Shortfall = &shortfall{*o.FirstShortfallDate, money.Round2(*o.FirstShortfallBalance)}
	}
	return out, nil
}

// finite 處理升級後的資料庫可能留下的 NaN 與無限大，它們不能寫成 JSON。
func finite(x float64) float64 {
	if math.IsNaN(x) || math.IsInf(x, 0) {
		return 0
	}
	return x
}
