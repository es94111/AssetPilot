package stocks

import (
	"context"
	"slices"
	"strings"

	"github.com/cockroachdb/apd/v3"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/money"
)

// 這個檔案的檢查都接受呼叫端的 pgx.Tx。檢查後還要寫入時，必須先在同一個交易裡
// 呼叫 store.LockOwner(ctx, tx, "stocks", ownerID)，否則兩個請求會看到同一批還沒賣出的股票。

// 股數最多 17 位有效數字，加總時不能捨入，否則剛好賣完會變成負的極小數。
var unrounded = apd.BaseContext.WithPrecision(60)

// closing 是一天收盤的持股。
type closing struct {
	date string
	held *apd.Decimal
}

// closings 計算每個有變動的日子收盤時的持股，依日期排序，包含只有股利紀錄、沒有買進的配股。
func closings(trades []TradeShares, dividends []DividendShares) ([]closing, error) {
	trades = slices.Clone(trades)
	slices.SortStableFunc(trades, func(a, b TradeShares) int { return strings.Compare(a.Date, b.Date) })
	trades, err := WithUnbooked(trades, dividends, func(t TradeShares) TradeShares { return t },
		func(d DividendShares) TradeShares { return TradeShares{Date: d.Date, Type: "buy", Shares: d.Shares} })
	if err != nil {
		return nil, err
	}
	var out []closing
	held := new(apd.Decimal)
	for _, t := range trades {
		next := new(apd.Decimal)
		switch t.Type {
		case "buy":
			_, err = unrounded.Add(next, held, decimal(t.Shares))
		case "sell":
			_, err = unrounded.Sub(next, held, decimal(t.Shares))
		default:
			continue
		}
		if err != nil {
			return nil, err
		}
		held = next
		if n := len(out); n > 0 && out[n-1].date == t.Date {
			out[n-1].held = held
		} else {
			out = append(out, closing{t.Date, held})
		}
	}
	return out, nil
}

// heldAt 是 date 當天收盤的持股。
func heldAt(days []closing, date string) *apd.Decimal {
	i, found := slices.BinarySearchFunc(days, date, func(d closing, date string) int { return strings.Compare(d.date, date) })
	if found {
		return days[i].held
	}
	if i == 0 {
		return new(apd.Decimal)
	}
	return days[i-1].held
}

// book 是一檔股票的交易與配股。
type book struct {
	trades    []TradeShares
	dividends []DividendShares
}

// loadBooks 讀取變更前後的帳，依 stockIDs 分組。
func loadBooks(ctx context.Context, db dbq.DBTX, ownerID string, stockIDs []string, c HoldingChanges) (before, after map[string]*book, err error) {
	q := dbq.New(db)
	before, after = map[string]*book{}, map[string]*book{}
	for _, id := range stockIDs {
		before[id], after[id] = &book{}, &book{}
	}
	trades, err := q.StockTradesForHoldings(ctx, dbq.StockTradesForHoldingsParams{UserID: ownerID, StockIds: stockIDs})
	if err != nil {
		return nil, nil, err
	}
	for _, t := range trades {
		v := TradeShares{t.Date, t.Type, t.Shares, t.Price, value(t.Note), value(t.LinkedDividendID)}
		before[t.StockID].trades = append(before[t.StockID].trades, v)
		if !slices.Contains(c.RemovedTrades, t.ID) {
			after[t.StockID].trades = append(after[t.StockID].trades, v)
		}
	}
	dividends, err := q.StockTradesDividendSharesOf(ctx, dbq.StockTradesDividendSharesOfParams{UserID: ownerID, StockIds: stockIDs})
	if err != nil {
		return nil, nil, err
	}
	for _, d := range dividends {
		v := DividendShares{d.ID, d.Date, d.Shares}
		before[d.StockID].dividends = append(before[d.StockID].dividends, v)
		if !slices.Contains(c.RemovedDividends, d.ID) {
			after[d.StockID].dividends = append(after[d.StockID].dividends, v)
		}
	}
	return before, after, nil
}

// SharesAtClose 對應 getSharesAtClose：date 當天收盤的持股，和持股頁的算法相同。
func SharesAtClose(ctx context.Context, db dbq.DBTX, ownerID, stockID, date string) (float64, error) {
	books, _, err := loadBooks(ctx, db, ownerID, []string{stockID}, HoldingChanges{})
	if err != nil {
		return 0, err
	}
	b := books[stockID]
	days, err := closings(b.trades, b.dividends)
	if err != nil {
		return 0, err
	}
	return number(heldAt(days, date)), nil
}

// History 是一檔股票每天收盤的持股。
type History struct{ days []closing }

// LoadHistories 一次讀出多檔股票的持股，查詢次數固定。股數和持股頁相同，包含只有股利紀錄、沒有買進的配股。
func LoadHistories(ctx context.Context, db dbq.DBTX, ownerID string, stockIDs []string) (map[string]History, error) {
	books, _, err := loadBooks(ctx, db, ownerID, stockIDs, HoldingChanges{})
	if err != nil {
		return nil, err
	}
	out := make(map[string]History, len(books))
	for id, b := range books {
		days, err := closings(b.trades, b.dividends)
		if err != nil {
			return nil, err
		}
		out[id] = History{days}
	}
	return out, nil
}

// At 是 date 當天收盤的持股。
func (h History) At(date string) float64 { return number(heldAt(h.days, date)) }

// Latest 是全部交易加總的持股，包含日期在未來的，和持股頁相同。
func (h History) Latest() float64 {
	if len(h.days) == 0 {
		return 0
	}
	return number(h.days[len(h.days)-1].held)
}

// MarketValue 是市值的原幣與台幣金額，都還沒四捨五入。用十進位計算，剛好在整數邊界時才不會少 1 元。
//
// 賣超的舊帳沒有市值，和儀表板、報表信相同。它不列在持股裡，算成負的會讓總市值和看得到的對不起來。
func MarketValue(shares, price, fx float64) (value, twd *apd.Decimal, err error) {
	c := apd.MakeErrDecimal(money.Default)
	value, twd = new(apd.Decimal), new(apd.Decimal)
	c.Mul(value, decimal(max(0, shares)), decimal(price))
	c.Mul(twd, value, decimal(fx))
	return value, twd, c.Err()
}

// DividendTWD 是一筆現金股利換算成台幣，取到整數。每一筆先取整再加總，持股頁、股利頁與年度月表才會是同一個數字。
func DividendTWD(cash, fx float64) (float64, error) {
	var out apd.Decimal
	if _, err := money.Default.Mul(&out, decimal(cash), decimal(fx)); err != nil {
		return 0, err
	}
	return RoundPlaces(&out, 0), nil
}

// HoldingChanges 是即將寫入的一次變更，新增的都屬於 FindWorsenedHolding 的第一檔股票。
// 股利改掉時，舊的放 RemovedDividends，新的放 AddedDividends。
type HoldingChanges struct {
	RemovedTrades    []string
	AddedTrades      []TradeShares
	RemovedDividends []string
	AddedDividends   []DividendShares
}

// WorsenedHolding 是變更後變得更糟的第一天，Shares 是那天收盤的持股。
type WorsenedHolding struct {
	Date   string  `json:"date"`
	Shares float64 `json:"shares"`
}

// Message 組出錯誤文字。action 是開頭，例如「此交易」得到
// 「此交易會造成 2026-01-06 持有量為負 (預期 -100 股)」。
func (w WorsenedHolding) Message(action string) string {
	return action + "會造成 " + w.Date + " 持有量為負 (預期 " + jsText(w.Shares) + " 股)"
}

// FindWorsenedHolding 對應 lib/stockHoldings.ts 的 findWorsenedHolding：
// 找出變更後第一個「收盤持股是負的，而且比變更前更少」的日子，沒有時是 nil。
//
// 新增、修改、刪除交易與股利都用這個規則：
//   - 持股和持股頁相同，包含只有股利紀錄、沒有買進的配股。
//   - 只看每天收盤，同一天的買賣可以相抵，和先進先出一致，不看輸入的先後。
//   - 逐日比較，之後的買進不能掩蓋中途的負持股。
//   - 原本就是負的日子只要沒有更糟就放行，舊帳才能一筆一筆慢慢修好。
func FindWorsenedHolding(ctx context.Context, db dbq.DBTX, ownerID string, stockIDs []string, c HoldingChanges) (*WorsenedHolding, error) {
	before, after, err := loadBooks(ctx, db, ownerID, stockIDs, c)
	if err != nil {
		return nil, err
	}
	if len(stockIDs) > 0 {
		first := after[stockIDs[0]]
		first.trades = append(first.trades, c.AddedTrades...)
		first.dividends = append(first.dividends, c.AddedDividends...)
	}
	ids := slices.Clone(stockIDs)
	slices.Sort(ids)
	var worst *WorsenedHolding
	for _, id := range slices.Compact(ids) {
		old, err := closings(before[id].trades, before[id].dividends)
		if err != nil {
			return nil, err
		}
		next, err := closings(after[id].trades, after[id].dividends)
		if err != nil {
			return nil, err
		}
		var days []string
		for _, d := range slices.Concat(old, next) {
			days = append(days, d.date)
		}
		slices.Sort(days)
		for _, day := range slices.Compact(days) {
			if held := heldAt(next, day); held.Sign() < 0 && held.Cmp(heldAt(old, day)) < 0 {
				if worst == nil || day < worst.Date {
					worst = &WorsenedHolding{day, number(held)}
				}
				break
			}
		}
	}
	return worst, nil
}
