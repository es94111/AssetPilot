package stocks

import (
	"cmp"
	"context"
	"slices"
	"strings"

	"github.com/cockroachdb/apd/v3"

	"github.com/es94111/AssetPilot/server/internal/dbq"
)

// TradeShares 是計算持股需要的交易欄位。
type TradeShares struct {
	Date, Type    string // Type 是 buy 或 sell
	Shares, Price float64
	Note          string
	DividendID    string // linked_dividend_id
}

// DividendShares 是一筆股利紀錄的配股。
type DividendShares struct {
	ID, Date string
	Shares   float64
}

// LoadDividendShares 讀取到 through 為止、有配股的股利，依股票分組。through 留空代表全部，配對買進時一定要用全部。
func LoadDividendShares(ctx context.Context, db dbq.DBTX, ownerID, through string) (map[string][]DividendShares, error) {
	rows, err := dbq.New(db).StockTradesDividendShares(ctx, dbq.StockTradesDividendSharesParams{UserID: ownerID, Through: cmp.Or(through, "9999-12-31")})
	if err != nil {
		return nil, err
	}
	out := map[string][]DividendShares{}
	for _, d := range rows {
		out[d.StockID] = append(out[d.StockID], DividendShares{d.ID, d.Date, d.Shares})
	}
	return out, nil
}

// UnbookedDividends 對應 unbookedStockDividendBuys：舊資料只有股利紀錄、沒有對應買進的配股，依日期排序。
// 持股、成本與賣出檢查都要把它們當成單價 0 的買進。
//
// trades 與 dividends 要是整本帳，配對好以後再看某一天的持股。買進可能被改到比較晚的日期，
// 只用那天以前的資料配對，會以為那次配股沒有買進，股數就多算了。
//
// 已經有買進的只能算一次，依序配對單價 0 的買進：
//  1. 有連結的，抵掉連結的那筆股利。
//  2. 沒有連結的，抵掉同一天、股數相同的股利。
//  3. 還有剩，而且備註是系統寫的配股（日期或股數被改過），依日期抵掉還沒配對的股利。
func UnbookedDividends(trades []TradeShares, dividends []DividendShares) ([]DividendShares, error) {
	type gap struct {
		DividendShares
		left *apd.Decimal
	}
	var c calc
	near := func(x *apd.Decimal) bool { return new(apd.Decimal).Abs(x).Cmp(apd.New(1, -3)) < 0 }
	var open []*gap
	for _, d := range dividends {
		if d.Shares > 0 {
			open = append(open, &gap{d, decimal(d.Shares)})
		}
	}
	if len(open) == 0 {
		return nil, nil
	}
	slices.SortStableFunc(open, func(a, b *gap) int { return cmp.Or(strings.Compare(a.Date, b.Date), strings.Compare(a.ID, b.ID)) })
	take := func(d *gap, shares *apd.Decimal) {
		if d.left = c.sub(d.left, shares); d.left.Sign() < 0 || near(d.left) {
			d.left = new(apd.Decimal)
		}
	}
	find := func(ok func(*gap) bool) *gap {
		if i := slices.IndexFunc(open, ok); i >= 0 {
			return open[i]
		}
		return nil
	}
	var free []TradeShares
	for _, t := range trades {
		if t.Type != "buy" || t.Price != 0 {
			continue
		}
		if d := find(func(d *gap) bool { return t.DividendID != "" && d.ID == t.DividendID }); d != nil {
			take(d, decimal(t.Shares))
		} else {
			free = append(free, t)
		}
	}
	spare := new(apd.Decimal)
	for _, t := range free {
		shares := decimal(t.Shares)
		if d := find(func(d *gap) bool {
			return t.DividendID == "" && d.Date == t.Date && d.left.Sign() > 0 && near(c.sub(d.left, shares))
		}); d != nil {
			d.left = new(apd.Decimal)
		} else if strings.Contains(t.Note, "[SYNTH] 股票股利") || strings.Contains(t.Note, "股票股利配發") {
			spare = c.add(spare, shares)
		}
	}
	var out []DividendShares
	for _, d := range open {
		used := spare
		if d.left.Cmp(used) < 0 {
			used = d.left
		}
		spare = c.sub(spare, used)
		if take(d, used); d.left.Sign() > 0 {
			out = append(out, DividendShares{d.ID, d.Date, number(d.left)})
		}
	}
	return out, c.err
}

// WithUnbooked 對應 withUnbookedStockDividends：在交易清單加上 UnbookedDividends，排在同一天的最後。
// rows 要已經依日期排序。view 取出一筆交易的欄位，buy 把一筆配股寫成單價 0 的買進。
func WithUnbooked[T any](rows []T, dividends []DividendShares, view func(T) TradeShares, buy func(DividendShares) T) ([]T, error) {
	if len(dividends) == 0 {
		return rows, nil
	}
	trades := make([]TradeShares, len(rows))
	for i, r := range rows {
		trades[i] = view(r)
	}
	missing, err := UnbookedDividends(trades, dividends)
	if err != nil || len(missing) == 0 {
		return rows, err
	}
	out := slices.Clone(rows)
	for _, d := range missing {
		out = append(out, buy(d))
	}
	slices.SortStableFunc(out, func(a, b T) int { return strings.Compare(view(a).Date, view(b).Date) })
	return out, nil
}
