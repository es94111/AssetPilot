package stocks

import (
	"context"
	"math"

	"github.com/es94111/AssetPilot/server/internal/dbq"
)

// legacyMatches 找出舊版股票股利的合成買進，以及每一筆可能屬於哪些股利。
//
// 舊資料沒有 linked_dividend_id，只能用日期與股數配對。matches[i] 是第 i 筆買進的候選股利編號。
func legacyMatches(ctx context.Context, db dbq.DBTX, ownerID, stockID string) (matches [][]int, dividends int, err error) {
	q := dbq.New(db)
	buys, err := q.StockTradesLegacyBuys(ctx, dbq.StockTradesLegacyBuysParams{UserID: ownerID, StockID: stockID})
	if err != nil || len(buys) == 0 {
		return nil, 0, err
	}
	unlinked, err := q.StockTradesUnlinkedDividends(ctx, dbq.StockTradesUnlinkedDividendsParams{UserID: ownerID, StockID: stockID})
	if err != nil {
		return nil, 0, err
	}
	matches = make([][]int, len(buys))
	for i, buy := range buys {
		for j, d := range unlinked {
			if d.Date == buy.Date && math.Abs(value(d.StockDividendShares)-buy.Shares) < 0.001 {
				matches[i] = append(matches[i], j)
			}
		}
	}
	return matches, len(unlinked), nil
}

// HasAmbiguousLegacyDividends 對應 hasAmbiguousLegacyStockDividendTransactions：
// 有舊版合成買進可以對到好幾筆股利，或好幾筆買進對到同一筆股利。
func HasAmbiguousLegacyDividends(ctx context.Context, db dbq.DBTX, ownerID, stockID string) (bool, error) {
	matches, dividends, err := legacyMatches(ctx, db, ownerID, stockID)
	if err != nil {
		return false, err
	}
	claimed := make([]int, dividends)
	for _, candidates := range matches {
		if len(candidates) > 1 {
			return true, nil
		}
		for _, j := range candidates {
			if claimed[j]++; claimed[j] > 1 {
				return true, nil
			}
		}
	}
	return false, nil
}

// HasUnmatchedLegacyDividends 對應 hasUnmatchedLegacyStockDividendTransactions：
// 沒辦法替每一筆舊版合成買進各找到一筆不同的股利。
func HasUnmatchedLegacyDividends(ctx context.Context, db dbq.DBTX, ownerID, stockID string) (bool, error) {
	matches, dividends, err := legacyMatches(ctx, db, ownerID, stockID)
	if err != nil {
		return false, err
	}
	owner := make([]int, dividends) // 已分配的買進編號加 1，0 是還沒分配
	var assign func(buy int, seen []bool) bool
	assign = func(buy int, seen []bool) bool {
		for _, j := range matches[buy] {
			if seen[j] {
				continue
			}
			seen[j] = true
			if owner[j] == 0 || assign(owner[j]-1, seen) {
				owner[j] = buy + 1
				return true
			}
		}
		return false
	}
	for buy := range matches {
		if !assign(buy, make([]bool, dividends)) {
			return true, nil
		}
	}
	return false, nil
}

// CannotExportLegacyDividends 對應 cannotExportLegacyStockDividends：匯出後再匯入，舊版配股會不會變多或變少。
//
// 對不到股利紀錄的買進（贈股，或股利紀錄已經刪除）會照一般交易匯出，不會少。但同一檔還有沒對到買進的
// 配股紀錄時，兩者可能是同一次配股，只是日期或股數被改過。兩份檔案都匯入會變成兩倍，所以不能匯出。
func CannotExportLegacyDividends(ctx context.Context, db dbq.DBTX, ownerID, stockID string) (bool, error) {
	if bad, err := HasAmbiguousLegacyDividends(ctx, db, ownerID, stockID); bad || err != nil {
		return bad, err
	}
	matches, dividends, err := legacyMatches(ctx, db, ownerID, stockID)
	matched := 0
	for _, candidates := range matches {
		if len(candidates) > 0 {
			matched++
		}
	}
	return matched < len(matches) && matched < dividends, err
}
