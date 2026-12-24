package stockapi

import (
	"cmp"
	"context"
	"time"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/stocks"
)

// stop 對應 StockRecurringStop，是啟用中的定期定額沒有買進的原因。資料表沒有欄位可存，
// 讀取清單時用進度和買進紀錄推算，不連外。空的 reason 代表沒有問題。
type stop struct {
	// account：扣款帳戶已經刪除。waiting：停在 since，還沒取得股價。amount：金額不足一股。
	// skipped：since 那一期沒有買進，當天沒有成交或計畫暫停過。noPrice：同上，而且連續兩期以上、超過 30 天。
	reason string
	since  string // 從哪一期開始，扣款帳戶刪除後還沒遇到任何一期時是空字串
}

const (
	waitingDays    = 3 // 週末與時差會讓一期晚幾天才處理
	noPriceDays    = 30
	noPricePeriods = 2 // 每月或每年一期的計畫，只錯過一期不能說是可能下市
	// 這天以前的買進沒有記是哪個計畫（v5.0.0 才開始記），認不出來的不能說沒有買。
	untrackedUntil = "2026-05-05"
)

// stopOf 對應 getStockRecurringStop。
func stopOf(p dbq.StockAPIPlanStopsRow, today string) stop {
	if !p.Active {
		return stop{}
	}
	next := func(period string) string { return nextDate(period, p.Frequency, p.StartDate) }
	at, _ := time.Parse(time.DateOnly, today)
	daysAgo := func(n int) string { return at.AddDate(0, 0, -n).Format(time.DateOnly) }
	// 順延到同一個交易日的幾期只買一次，不算沒有買進。
	since := scheduled(p.BoughtPeriod, p.Frequency, p.StartDate)
	for since != "" && since <= cmp.Or(p.BoughtDate, untrackedUntil) {
		since = next(since)
	}
	if since > p.LastPeriod {
		since = ""
	}
	if p.AccountMissing {
		return stop{"account", since}
	}
	if due := scheduled(p.LastPeriod, p.Frequency, p.StartDate); due != "" && due < daysAgo(waitingDays) {
		return stop{"waiting", due}
	}
	if since == "" {
		return stop{}
	}
	market, price, amount := stocks.NormalizeMarket(p.Market), finite(p.CurrentPrice), finite(p.Amount)
	if !(amount > 0) {
		amount = finite(p.Shares) * finite(p.Price)
	}
	if price > 0 && !stocks.ValidShares(stocks.SharesForAmount(amount, price, market), market) {
		return stop{"amount", since}
	}
	periods := 0
	for day := since; day != "" && day <= p.LastPeriod && periods < noPricePeriods; day = next(day) {
		periods++
	}
	if periods >= noPricePeriods && since < daysAgo(noPriceDays) {
		return stop{"noPrice", since}
	}
	return stop{"skipped", since}
}

// addStops 在清單的每個計畫接上上次買進日與停住的原因。
func addStops(ctx context.Context, db dbq.DBTX, ownerID, today string, plans []object) error {
	rows, err := dbq.New(db).StockAPIPlanStops(ctx, ownerID)
	if err != nil {
		return err
	}
	byID := map[string]dbq.StockAPIPlanStopsRow{}
	for _, r := range rows {
		byID[r.ID] = r
	}
	orNull := func(s string) any {
		if s == "" {
			return nil
		}
		return s
	}
	for i := range plans {
		id, _ := plans[i].values["id"].(string)
		r := byID[id]
		s := stopOf(r, today)
		plans[i].set("lastBoughtDate", orNull(r.BoughtDate))
		plans[i].set("stopReason", orNull(s.reason))
		plans[i].set("stopSince", orNull(s.since))
	}
	return nil
}
