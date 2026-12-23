package stocks

import (
	"context"

	"github.com/es94111/AssetPilot/server/internal/dbq"
)

// TradeChange 對應 DayTradeTransactionChange，是即將寫入的一筆交易。
type TradeChange struct {
	ID               string
	StockID          string
	Date             string
	Type             string // buy 或 sell
	Shares           float64
	Price            float64
	AccountID        string
	DayTrade         bool
	Note             string
	LinkedDividendID string
}

// cashBuy 是當沖可以抵用的現款買進，不含配股、股利再投資與其他合成交易。
func (t TradeChange) cashBuy() bool {
	return t.Type == "buy" && t.Price > 0 && t.LinkedDividendID == "" && !IsProtectedTransaction(t.Note)
}

type tradeDay struct{ stockID, date, accountID string }

func (d tradeDay) load(ctx context.Context, db dbq.DBTX, ownerID string) ([]TradeChange, error) {
	rows, err := dbq.New(db).StockTradesOnDay(ctx, dbq.StockTradesOnDayParams{
		UserID: ownerID, StockID: d.stockID, Date: d.date, AccountID: d.accountID,
	})
	if err != nil {
		return nil, err
	}
	trades := make([]TradeChange, len(rows))
	for i, r := range rows {
		trades[i] = TradeChange{
			ID: r.ID, StockID: d.stockID, Date: d.date, Type: r.Type, Shares: r.Shares, Price: r.Price, AccountID: d.accountID,
			DayTrade: Flag(r.DayTrade), Note: value(r.Note), LinkedDividendID: value(r.LinkedDividendID),
		}
	}
	return trades, nil
}

// HasQualifyingDayTradePurchase 對應 hasQualifyingDayTradePurchase：同帳戶、同日、同標的的現款買進，
// 扣掉當天其他賣出後，還夠這筆當沖賣出。修改時 excludeID 傳原本的交易，新增時留空。
func HasQualifyingDayTradePurchase(ctx context.Context, db dbq.DBTX, ownerID, stockID, date string, shares float64, accountID, excludeID string) (bool, error) {
	if accountID == "" {
		return false, nil
	}
	trades, err := tradeDay{stockID, date, accountID}.load(ctx, db, ownerID)
	if err != nil {
		return false, err
	}
	var c calc
	bought, sold := decimal(0), decimal(0)
	for _, t := range trades {
		switch {
		case t.cashBuy():
			bought = c.add(bought, decimal(t.Shares))
		case t.Type == "sell" && t.ID != excludeID:
			sold = c.add(sold, decimal(t.Shares))
		}
	}
	return c.sub(bought, sold).Cmp(decimal(shares)) >= 0, c.err
}

// HasValidDayTradeCoverage 對應 hasValidDayTradeCoverageAfterChanges：寫入 changes（同 ID 的取代原本的）、
// 刪除 deletedIDs 之後，有當沖賣出的那些日子，現款買進仍要涵蓋當天所有賣出。
func HasValidDayTradeCoverage(ctx context.Context, db dbq.DBTX, ownerID string, changes []TradeChange, deletedIDs []string) (bool, error) {
	replaced, days := map[string]bool{}, map[tradeDay]bool{}
	ids := append([]string{}, deletedIDs...)
	for _, t := range changes {
		ids = append(ids, t.ID)
		days[tradeDay{t.StockID, t.Date, t.AccountID}] = true
	}
	for _, id := range ids {
		replaced[id] = true
	}
	before, err := dbq.New(db).StockTradesDays(ctx, dbq.StockTradesDaysParams{UserID: ownerID, Ids: ids})
	if err != nil {
		return false, err
	}
	for _, r := range before {
		days[tradeDay{r.StockID, r.Date, r.AccountID}] = true
	}
	for day := range days {
		trades, err := day.load(ctx, db, ownerID)
		if err != nil {
			return false, err
		}
		var c calc
		marked, bought, sold := false, decimal(0), decimal(0)
		count := func(t TradeChange) {
			switch {
			case t.cashBuy():
				bought = c.add(bought, decimal(t.Shares))
			case t.Type == "sell":
				sold = c.add(sold, decimal(t.Shares))
				marked = marked || t.DayTrade
			}
		}
		for _, t := range trades {
			if !replaced[t.ID] {
				count(t)
			}
		}
		for _, t := range changes {
			if (tradeDay{t.StockID, t.Date, t.AccountID}) == day {
				count(t)
			}
		}
		if c.err != nil {
			return false, c.err
		}
		if marked && bought.Cmp(sold) < 0 {
			return false, nil
		}
	}
	return true, nil
}
