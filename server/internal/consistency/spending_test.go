package consistency

import (
	"fmt"
	"regexp"
	"slices"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/budgets"
	"github.com/es94111/AssetPilot/server/internal/statsreport"
	"github.com/es94111/AssetPilot/server/internal/testapp"
)

type budget struct {
	ID           string
	CategoryID   *string
	Amount, Used float64
}

type categoryNode struct {
	CategoryID           *string
	ParentID, ParentName string
	Name                 string
	Total                float64
}

type report struct {
	Total             float64
	CategoryBreakdown []categoryNode
}

// spentOn 把報表的分類加成「某一類花了多少」，父分類包含子分類。
func (r report) spentOn(category string) (total float64) {
	for _, n := range r.CategoryBreakdown {
		if n.ParentID == category || n.CategoryID != nil && *n.CategoryID == category {
			total += n.Total
		}
	}
	return total
}

var mailRow = regexp.MustCompile(`\d\. ([^<]+)</td><td[^>]*>([^<]+)</td>`)

// 某一類花了多少：預算、報表、首頁、公開 API、AI 工具、匯出、推播、存錢目標、報表信與年度月表都相同，發票的拆分也一樣。
func TestCategorySpending(t *testing.T) {
	newHouse(t).each(func(t *testing.T, h house, b book) {
		id := func(name string) string { return b.owner + "-" + name }
		month := get[report](h, b, "/api/reports?type=expense&from=2026-12-01&to=2026-12-31")
		// 直接寫出答案，才不會大家一起錯。個人帳本的大賣場拆成餐飲與家用，午餐那筆拆出飯店 200。
		want := map[string]float64{"food": 1400, "lunch": 300, "home": 1690, "trip": 3781, "hotel": 3448, "deleted": 60, "": 7571}
		if b.ledger != "" { // 沒有發票
			want = map[string]float64{"food": 2000, "lunch": 500, "home": 1290, "trip": 3581, "hotel": 3248, "deleted": 60, "": 7571}
		}
		for name, amount := range want {
			if name == "" {
				same(t, "報表的合計", month.Total, amount)
			} else {
				same(t, "報表的 "+name, month.spentOn(id(name)), amount)
			}
		}
		lists := map[string][]budget{
			"預算頁":     get[[]budget](h, b, "/api/budgets?yearMonth=2026-12"),
			"全部月份的預算": get[[]budget](h, b, "/api/budgets"),
			"公開 API":  public[struct{ Budgets []budget }](h, b, "/budgets?yearMonth=2026-12").Budgets,
			"AI 工具":   tool[struct{ Items []budget }](h, b, "list_budgets", map[string]any{"yearMonth": "2026-12"}).Items,
		}
		var over []string
		for where, list := range lists {
			if len(list) < 7 {
				t.Errorf("%s只有 %d 筆", where, len(list))
			}
			for _, item := range list {
				category := ""
				if item.CategoryID != nil {
					category = strings.TrimPrefix(*item.CategoryID, b.owner+"-")
				}
				if item.ID == id("b-old") {
					before := get[report](h, b, "/api/reports?type=expense&from=2026-11-01&to=2026-11-30")
					same(t, where+"上個月的旅行", item.Used, before.spentOn(id("trip")))
					continue
				}
				same(t, where+"的「"+category+"」", item.Used, want[category])
				if where == "預算頁" && item.Used > item.Amount {
					over = append(over, item.ID)
				}
			}
		}
		pushed, err := budgets.Exceeded(t.Context(), h.s.Pool, b.owner, "2026-12")
		slices.Sort(pushed)
		slices.Sort(over)
		if err != nil || !slices.Equal(pushed, over) || len(over) != map[string]int{"": 4, "home": 3}[b.ledger] {
			t.Errorf("推播 %v，畫面上超出的是 %v（%v）", pushed, over, err)
		}

		home := get[struct {
			Expense    float64
			Categories []struct {
				CategoryID *string
				Amount     float64
			}
		}](h, b, "/api/home?yearMonth=2026-12")
		same(t, "首頁的支出", home.Expense, want[""])
		sum := 0.0
		for _, c := range home.Categories {
			sum += c.Amount
			if c.CategoryID != nil {
				same(t, "首頁的 "+*c.CategoryID, c.Amount, want[strings.TrimPrefix(*c.CategoryID, b.owner+"-")])
			}
		}
		same(t, "首頁各類的合計", sum, want[""])

		summary := tool[report](h, b, "get_transactions_summary", map[string]any{"type": "expense", "dateFrom": "2026-12-01", "dateTo": "2026-12-31"})
		same(t, "AI 工具的合計", summary.Total, want[""])

		soFar := get[report](h, b, "/api/reports?type=expense&from=2026-12-01&to="+b.today)
		longer := get[report](h, b, "/api/reports?type=expense&from=2026-11-01&to="+b.today)
		for _, g := range get[[]struct {
			ID                string
			ContributedAmount float64
		}](h, b, "/api/goals") {
			switch g.ID {
			case id("g-food"):
				same(t, "餐飲的目標", g.ContributedAmount, soFar.spentOn(id("food")))
			case id("g-hotel"):
				same(t, "飯店的目標", g.ContributedAmount, longer.spentOn(id("hotel")))
			}
		}

		mail, err := statsreport.From(h.a.Deps).Build(t.Context(), b.owner, "daily", "Asia/Taipei", "u", "u@example.test", testapp.Now)
		if err != nil {
			t.Fatal(err)
		}
		names, rows := map[string]string{"餐飲": "food", "家用": "home", "旅行": "trip"}, mailRow.FindAllStringSubmatch(mail.HTML, -1)
		found := 0
		for _, row := range rows {
			if name, ok := names[row[1]]; ok {
				found++
				if text := fmt.Sprintf("%.0f", want[name]); strings.NewReplacer(",", "", "TWD", "", " ", "").Replace(row[2]) != text {
					t.Errorf("報表信的%s是 %s，應為 %s", row[1], row[2], text)
				}
			}
		}
		if found != 3 {
			t.Errorf("報表信只看到 %d 類：%q", found, rows)
		}

		if b.ledger != "" {
			return // 年度月表與匯出只核對個人帳本：月表永遠是自己的
		}
		same(t, "年度月表的午餐", boardSpent(h, b, "餐飲", "午餐"), want["lunch"])
		same(t, "年度月表的家用", boardSpent(h, b, "", "家用"), want["home"])
		same(t, "年度月表的飯店", boardSpent(h, b, "旅行", "飯店"), want["hotel"])
		csv := h.a.Do(b.user, "GET", "/api/reports/export?type=expense&from=2026-12-01&to=2026-12-31", nil).Body.String()
		for _, line := range []string{"午餐,300", "飯店,3448", "家用,（其他）,1690"} {
			if !strings.Contains(csv, line) {
				t.Errorf("匯出的報表沒有「%s」：\n%s", line, csv)
			}
		}
	})
}

type board struct {
	InfoBoard struct {
		IncompleteMonths []int
		MissingRates     []string
		UnpricedStocks   int
		Sections         []struct {
			Tone string
			Rows []struct {
				Group, Item string
				Values      [12]float64
			}
		}
	}
}

// boardSpent 是年度月表 12 月某個分類的支出。
func boardSpent(h house, b book, group, item string) (total float64) {
	for _, s := range get[board](h, b, "/api/reports?include=infoBoard").InfoBoard.Sections {
		for _, r := range s.Rows {
			if s.Tone == "expense" && r.Group == group && r.Item == item {
				total += r.Values[11]
			}
		}
	}
	return total
}
