package dashboard

import (
	"cmp"
	"math"
	"math/rand/v2"
	"slices"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/accounts"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/reports"
	"github.com/es94111/AssetPilot/server/internal/stocks/stockapi"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

type accountRow struct {
	Currency         string
	Category         string
	Balance          float64
	TWDAccumulated   float64
	ExcludeFromTotal bool
}

func near(a, b float64) bool { return math.Abs(a-b) < 0.005 }

// 首頁的數字和現有頁面完全相同：收支等於儀表板，分類等於報表，現金與欠款等於帳戶頁，股票等於持股頁。
// 資料是 seed 的亂數資料，包含外幣、發票拆分、已刪除的分類、賣超、沒有股價的股票與升級留下的怪資料。
func TestHomeMatchesPages(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	seed(t, s, rand.New(rand.NewPCG(1, 2)))
	register := []func(*httpapi.Router, *core.Deps){Register, reports.Register, accounts.Register, stockapi.Register}
	seen := map[string]int{} // 確認亂數資料真的涵蓋了要比對的情況
	for _, c := range scenes {
		a := testapi.NewAt(t, s, c.at, register...)
		get := func(path string, out any) { t.Helper(); decode(t, a.Do(c.user, "GET", path, ""), out) }
		this := c.at.In(time.FixedZone("", 8*3600))
		for back := -1; back <= 3; back++ {
			month := time.Date(this.Year(), this.Month()-time.Month(back), 1, 0, 0, 0, 0, time.UTC).Format("2006-01")
			where := c.user + " " + month
			var home homePayload
			var old payload
			get("/api/home?yearMonth="+month, &home)
			get("/api/dashboard?yearMonth="+month, &old)
			if home.Income != old.Income || home.Expense != old.Expense || home.Net != old.Net {
				t.Errorf("%s 的收支是 %v %v %v，儀表板是 %v %v %v", where, home.Income, home.Expense, home.Net, old.Income, old.Expense, old.Net)
			}
			if p := old.Comparison.Previous; (p == nil) != (home.Previous == nil) || p != nil && (home.Previous.Income != p.Income || home.Previous.Expense != p.Expense || home.Previous.Through != old.Comparison.Window.PreviousEnd) {
				t.Errorf("%s 的上期是 %+v，儀表板是 %+v", where, home.Previous, p)
			}
			if home.Todo.Uncategorized != old.Attention.UncategorizedCount || home.Todo.Recurring < old.Attention.RecurringNeedsAttention { // 儀表板只算已經標示的
				t.Errorf("%s 的待辦是 %+v，儀表板是 %+v", where, home.Todo, old.Attention)
			}
			if o := old.CashOutlook; o.Available && o.FirstShortfallDate != nil {
				if home.Todo.Shortfall == nil || home.Todo.Shortfall.Date != *o.FirstShortfallDate || !near(home.Todo.Shortfall.Balance, *o.FirstShortfallBalance) {
					t.Errorf("%s 的餘額不足是 %+v，儀表板是 %v %v", where, home.Todo.Shortfall, *o.FirstShortfallDate, *o.FirstShortfallBalance)
				}
			} else if home.Todo.Shortfall != nil {
				t.Errorf("%s 不應該有餘額不足：%+v", where, home.Todo.Shortfall)
			}
			var ids, oldIDs []any
			for _, r := range home.Recent {
				ids = append(ids, r["id"])
			}
			for _, r := range old.Recent {
				oldIDs = append(oldIDs, r["id"])
			}
			if !slices.Equal(ids, oldIDs) {
				t.Errorf("%s 的最近交易是 %v，儀表板是 %v", where, ids, oldIDs)
			}
			sum := home.ExpenseAfterToday
			for _, v := range home.Daily {
				sum += v
			}
			if !near(sum, home.Expense) {
				t.Errorf("%s 每天加起來是 %v，支出是 %v", where, sum, home.Expense)
			}
			if home.ExpenseAfterToday > 0 {
				seen["今天以後的支出"]++
			}
			sum = 0
			for _, v := range home.PreviousDaily {
				sum += v
			}
			if home.Previous != nil && !home.Current && !near(sum, home.Previous.Expense) {
				t.Errorf("%s 上個月每天加起來是 %v，整月是 %v", where, sum, home.Previous.Expense)
			}

			for kind, list := range map[string][]homeCategory{"expense": home.Categories, "income": home.IncomeCategories} {
				var report reports.Summary
				get("/api/reports?type="+kind+"&from="+month+"-01&to="+reports.LastDate(month), &report)
				before := map[string]float64{}
				if home.Previous != nil {
					var previous reports.Summary
					get("/api/reports?type="+kind+"&from="+home.Previous.Through[:7]+"-01&to="+home.Previous.Through, &previous)
					before = parents(previous.CategoryBreakdown)
				}
				want, got := parents(report.CategoryBreakdown), map[string]float64{}
				for _, v := range list {
					id := cmp.Or(deref(v.CategoryID), noCategory)
					got[id] = v.Amount
					if !near(v.Previous, before[id]) {
						t.Errorf("%s 的 %s 分類 %s 上期是 %v，報表是 %v", where, kind, v.Name, v.Previous, before[id])
					}
					if v.CategoryID == nil {
						seen["沒有分類"]++
					}
				}
				if len(got) != len(want) || len(list) != len(want) {
					t.Errorf("%s 的 %s 分類有 %d 個，報表有 %d 個", where, kind, len(list), len(want))
				}
				for id, v := range want {
					if !near(got[id], v) {
						t.Errorf("%s 的 %s 分類 %s 是 %v，報表是 %v", where, kind, id, got[id], v)
					}
				}
				if !slices.IsSortedFunc(list, func(a, b homeCategory) int { return cmp.Compare(b.Amount, a.Amount) }) {
					t.Errorf("%s 的 %s 分類沒有由大到小", where, kind)
				}
			}

			if back != 0 {
				continue
			}
			var rows []accountRow
			get("/api/accounts", &rows)
			var cash, debt float64
			for _, r := range rows {
				if r.ExcludeFromTotal || slices.Contains(home.NetWorth.MissingRates, r.Currency) {
					continue
				}
				if r.Category == accounts.CreditCard && r.TWDAccumulated < 0 {
					debt += r.TWDAccumulated
					seen["信用卡欠款"]++
				} else {
					cash += r.TWDAccumulated
				}
			}
			var held struct {
				Stocks []struct {
					TotalShares, CurrentPrice float64
				}
				PortfolioSummary struct{ TotalMarketValue float64 }
			}
			get("/api/stocks", &held)
			unpriced := 0
			for _, h := range held.Stocks {
				if h.TotalShares > 0 && h.CurrentPrice <= 0 {
					unpriced++
					seen["沒有股價"]++
				}
			}
			n := home.NetWorth
			if !near(n.Cash, cash) || !near(n.Debt, debt) || n.Stocks != held.PortfolioSummary.TotalMarketValue || n.UnpricedStocks != unpriced || !near(n.Total, cash+debt+n.Stocks) {
				t.Errorf("%s 的總資產是 %+v，帳戶頁 %v %v，持股頁 %v，沒有股價 %d 檔", where, n, cash, debt, held.PortfolioSummary.TotalMarketValue, unpriced)
			}
			var trend struct{ Points []worthPoint }
			get("/api/net-worth", &trend)
			if last := trend.Points[len(trend.Points)-1]; len(trend.Points) != 12 || last.Date != home.Today || last.Total != n.Total || last.Cash != n.Cash || last.Stocks != n.Stocks || last.Debt != n.Debt {
				t.Errorf("%s 走勢的最後一點是 %+v，首頁是 %+v", where, last, n)
			}
		}
	}
	for _, what := range []string{"今天以後的支出", "沒有分類", "信用卡欠款", "沒有股價"} {
		if seen[what] == 0 {
			t.Errorf("測試資料沒有涵蓋「%s」", what)
		}
	}
}

func parents(nodes []reports.CategoryNode) map[string]float64 {
	out := map[string]float64{}
	for _, n := range nodes {
		out[n.ParentID] = money.Round2(out[n.ParentID] + n.Total)
	}
	return out
}
