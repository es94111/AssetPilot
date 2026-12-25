package dashboard

import (
	"context"
	"math"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/accounts"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/recurring"
	"github.com/es94111/AssetPilot/server/internal/reports"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/usersettings"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

const maxGoalReminders = 3

// payload 對應 DashboardResponse。
type payload struct {
	YearMonth          string                  `json:"yearMonth"`
	Income             float64                 `json:"income"`
	Expense            float64                 `json:"expense"`
	Net                float64                 `json:"net"`
	TodayExpense       float64                 `json:"todayExpense"`
	BankBalance        float64                 `json:"bankBalance"`
	StockMarketValue   float64                 `json:"stockMarketValue"`
	DataStatus         dataStatus              `json:"dataStatus"`
	Attention          attention               `json:"attention"`
	GoalReminders      []accounts.GoalReminder `json:"goalReminders"`
	Preferences        usersettings.Dashboard  `json:"preferences"`
	Comparison         comparison              `json:"comparison"`
	PortfolioHealth    PortfolioHealth         `json:"portfolioHealth"`
	CashOutlook        CashOutlook             `json:"cashOutlook"`
	CatBreakdown       []reports.CategoryNode  `json:"catBreakdown"`
	IncomeCatBreakdown []reports.CategoryNode  `json:"incomeCatBreakdown"`
	Recent             []map[string]any        `json:"recent"` // 交易的所有欄位，加上分類名稱與顏色
}

type dataStatus struct {
	GeneratedAt          int64 `json:"generatedAt"`
	UnpricedHoldingCount int   `json:"unpricedHoldingCount"`
}

type attention struct {
	RecurringNeedsAttention  int     `json:"recurringNeedsAttentionCount"`
	UncategorizedCount       int64   `json:"uncategorizedTransactionCount"`
	UncategorizedTotalAmount float64 `json:"uncategorizedAmount"`
}

type flow struct {
	Income  float64 `json:"income"`
	Expense float64 `json:"expense"`
	Net     float64 `json:"net"`
}

// comparison 是本期與上期的比較。選了未來的月份時沒有上期，Window、Previous 與 Delta 都是 null。
type comparison struct {
	Available     bool              `json:"available"`
	CurrentCount  int               `json:"currentTransactionCount"`
	PreviousCount int               `json:"previousTransactionCount"`
	Window        *ComparisonWindow `json:"window"`
	Current       flow              `json:"current"`
	Previous      *flow             `json:"previous"`
	Delta         *flow             `json:"delta"`
	Drivers       []ChangeDriver    `json:"drivers"`
}

// load 對應 computeDashboardPayload，不含版面偏好。month 留空代表使用者時區的本月。
//
// 收支、帳戶與固定收支屬於帳本；股票屬於登入的人，不隨帳本改變。
// Node 只有收支彙總在同一個快照裡讀，這裡全部都用同一個，各區塊才不會互相矛盾。
func load(ctx context.Context, tx pgx.Tx, now time.Time, id auth.Identity, month string) (payload, error) {
	today, err := usertime.Today(now, id.Timezone)
	if err != nil {
		return payload{}, err
	}
	if month == "" {
		month = today[:7]
	}
	out := payload{YearMonth: month, DataStatus: dataStatus{GeneratedAt: now.UnixMilli()}}
	totals, err := reports.LoadIncomeExpense(ctx, tx, now, id.OwnerID, month+"-01", reports.LastDate(month), id.Timezone)
	if err != nil {
		return payload{}, err
	}
	out.Income, out.Expense, out.Net = totals.Income.Total, totals.Expense.Total, totals.NetTotal
	out.IncomeCatBreakdown, out.CatBreakdown = totals.Income.CategoryBreakdown, totals.Expense.CategoryBreakdown

	q := dbq.New(reports.NodePlan(tx))
	if out.TodayExpense, err = q.DashboardTodayExpense(ctx, dbq.DashboardTodayExpenseParams{UserID: id.OwnerID, Today: today}); err != nil {
		return payload{}, err
	}
	portfolio, err := LoadPortfolio(ctx, tx, id.ActorID)
	if err != nil {
		return payload{}, err
	}
	out.StockMarketValue, out.PortfolioHealth = portfolio.MarketValue, portfolio.Health
	out.DataStatus.UnpricedHoldingCount = portfolio.UnpricedHoldingCount

	bank, err := loadBankStatus(ctx, tx, id.OwnerID, today)
	if err != nil {
		return payload{}, err
	}
	out.BankBalance = bank.balance
	schedules, needAttention, err := loadSchedules(ctx, q, id.OwnerID, bank)
	if err != nil {
		return payload{}, err
	}
	var drivers []ChangeDriver
	if out.Comparison, drivers, err = compare(ctx, tx, id.OwnerID, month, today); err != nil {
		return payload{}, err
	}
	order, err := rankNames(ctx, q, schedules, drivers)
	if err != nil {
		return payload{}, err
	}
	out.Comparison.Drivers = topDrivers(drivers, order, maxDrivers)
	out.CashOutlook = cashOutlook(today, forecastDays, bank.forecast, len(bank.accounts), schedules, order)

	if out.GoalReminders, err = accounts.GoalReminders(ctx, tx, id.OwnerID, today, maxGoalReminders); err != nil {
		return payload{}, err
	}
	uncategorized, err := q.DashboardUncategorized(ctx, dbq.DashboardUncategorizedParams{UserID: id.OwnerID, Month: month})
	if err != nil {
		return payload{}, err
	}
	out.Attention = attention{needAttention, uncategorized.Count, uncategorized.Total}
	out.Recent, err = recent(ctx, reports.NodePlan(tx), id.OwnerID, month)
	return out, err
}

// recent 列出這個月最近的 5 筆收支。Node 直接輸出資料庫整列，所以不用固定欄位的查詢。
func recent(ctx context.Context, db dbq.DBTX, ownerID, month string) ([]map[string]any, error) {
	rows, err := db.Query(ctx, `SELECT t.*, c.name AS cat_name, c.color AS cat_color
		FROM transactions t LEFT JOIN categories c ON t.category_id = c.id AND c.user_id = t.user_id
		WHERE t.user_id = $1 AND t.type IN ('income','expense') AND t.exclude_from_stats = 0 AND t.date LIKE $2::text || '%'
		ORDER BY t.date DESC, t.created_at DESC LIMIT 5`, ownerID, month)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, store.RowMap)
}

// compare 比較 month 與前一個月，回傳有增減的分類。
func compare(ctx context.Context, db dbq.DBTX, ownerID, month, today string) (comparison, []ChangeDriver, error) {
	w := comparisonWindow(month, today)
	if w == nil {
		return comparison{}, []ChangeDriver{}, nil
	}
	current, err := reports.LoadPeriod(ctx, db, ownerID, w.CurrentStart, w.CurrentEnd)
	if err != nil {
		return comparison{}, nil, err
	}
	previous, err := reports.LoadPeriod(ctx, db, ownerID, w.PreviousStart, w.PreviousEnd)
	if err != nil {
		return comparison{}, nil, err
	}
	change, err := current.Minus(previous)
	if err != nil {
		return comparison{}, nil, err
	}
	out := comparison{
		Available: previous.Count > 0, CurrentCount: current.Count, PreviousCount: previous.Count, Window: w,
		Previous: &flow{}, Delta: &flow{},
	}
	for target, p := range map[*flow]reports.Period{&out.Current: current, out.Previous: previous, out.Delta: change} {
		if target.Income, target.Expense, target.Net, err = p.Amounts(); err != nil {
			return comparison{}, nil, err
		}
	}
	drivers, err := changeDrivers(current.Categories, previous.Categories)
	return out, drivers, err
}

// loadSchedules 讀取啟用中的固定收支，並回傳需要處理的筆數。
// 帳戶或分類已經不存在、不是銀行帳戶、日期或匯率無效的，都不列入預測。
func loadSchedules(ctx context.Context, q *dbq.Queries, ownerID string, bank bankStatus) ([]schedule, int, error) {
	rows, err := q.DashboardRecurring(ctx, ownerID)
	if err != nil {
		return nil, 0, err
	}
	out, needAttention := make([]schedule, len(rows)), 0
	for i, r := range rows {
		flagged := deref(r.NeedsAttention)
		if flagged == 1 {
			needAttention++
		}
		s := schedule{
			ID: r.ID, Type: "expense", Frequency: r.Frequency, StartDate: deref(r.StartDate), LastGenerated: deref(r.LastGenerated), Note: deref(r.Note),
		}
		in := scheduledImpact{Amount: r.Amount, Currency: deref(r.Currency)}
		if in.StoredRate = jsin.Number(deref(r.FxRate)); math.IsNaN(in.StoredRate) {
			in.StoredRate = 0
		}
		switch r.Type {
		case "income":
			s.Type = "income"
		case "expense":
			in.Fee = deref(r.FxFee)
		}
		account, isBank := bank.accounts[deref(r.AccountID)]
		usable := false
		if isBank {
			in.AccountCurrency, in.AccountRate = account.currency, account.rate
			if money.NormalizeCurrency(in.Currency) != money.NormalizeCurrency(account.currency) {
				in.Amount = recurring.InTWD(r.Amount, r.Currency) // 幣別不同時，帳戶扣的是入帳的台幣金額
			}
			if s.Amount, usable, err = accountImpact(in); err != nil {
				return nil, 0, err
			}
		}
		anchor := s.LastGenerated
		if anchor == "" {
			anchor = s.StartDate
		}
		s.Included = usable && flagged == 0 && r.MatchedAccountID != nil &&
			(deref(r.CategoryID) == "" || r.MatchedCategoryID != nil) &&
			(r.Type == "income" || r.Type == "expense") && knownFrequency(r.Frequency) && usertime.ValidDate(anchor)
		out[i] = s
	}
	return out, needAttention, nil
}

func knownFrequency(f string) bool {
	return f == "daily" || f == "weekly" || f == "monthly" || f == "yearly"
}

// rankNames 一次取得所有要比較的名稱在 en-US 語系的順位。
func rankNames(ctx context.Context, q *dbq.Queries, schedules []schedule, drivers []ChangeDriver) (ranks, error) {
	order := ranks{}
	for _, s := range schedules {
		if s.Included {
			order[s.ID], order[s.Note] = 0, 0
		}
	}
	for _, d := range drivers {
		order[d.Name] = 0
	}
	if len(order) < 2 {
		return order, nil
	}
	names := make([]string, 0, len(order))
	for name := range order {
		names = append(names, name)
	}
	rows, err := q.DashboardNameRanks(ctx, names)
	if err != nil {
		return nil, err
	}
	for _, r := range rows {
		order[r.Name] = r.Rank
	}
	return order, nil
}
