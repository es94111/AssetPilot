package dividends

import (
	"context"
	"math"
	"strings"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/stocks"
)

// target 是要修改或刪除的一筆股利，內容是資料庫裡原本的值。
type target struct {
	id, stockID, date string
	shares            float64 // 股票股利
}

type (
	linkedBuy = dbq.DividendsLinkedBuysRow
	legacyBuy = dbq.DividendsLegacyBuysRow
)

// attachment 是屬於一筆股利的合成買進。
type attachment struct {
	linked []linkedBuy // 以 linked_dividend_id 連結
	legacy *legacyBuy  // 舊版資料，沒有連結欄位
}

func (a attachment) ids() []string {
	var out []string
	for _, b := range a.linked {
		out = append(out, b.ID)
	}
	if a.legacy != nil {
		out = append(out, a.legacy.ID)
	}
	return out
}

// legacyLots 替舊版的股票股利找出合成買進。舊資料沒有連結欄位，只能用日期與股數辨認，
// 只要分不清楚就拒絕整個請求，不用猜的：刪錯會改變成本，漏刪會多出沒有來源的股票。
type legacyLots struct {
	tx      pgx.Tx
	ownerID string
	action  string                 // 更新、刪除、批次刪除，會出現在錯誤文字裡
	checked map[string][]legacyBuy // 已確認可以配對的股票
}

func (l *legacyLots) reject(reason, advice string) error {
	return conflict(reason + "，無法安全" + l.action + "；" + advice)
}

// buys 讀取一檔股票所有的舊版合成買進，並確認每一筆都剛好對到一筆股利。
func (l *legacyLots) buys(ctx context.Context, stockID string) ([]legacyBuy, error) {
	if buys, ok := l.checked[stockID]; ok {
		return buys, nil
	}
	buys, err := dbq.New(l.tx).DividendsLegacyBuys(ctx, dbq.DividendsLegacyBuysParams{UserID: l.ownerID, StockID: stockID})
	if err != nil {
		return nil, err
	}
	if len(buys) > 0 {
		bad, err := stocks.HasUnmatchedLegacyDividends(ctx, l.tx, l.ownerID, stockID)
		if err == nil && !bad {
			bad, err = stocks.HasAmbiguousLegacyDividends(ctx, l.tx, l.ownerID, stockID)
		}
		if err != nil {
			return nil, err
		}
		if bad {
			return nil, l.reject("此股票有無法配對的舊版股票股利合成紀錄", "請先整理後再試")
		}
	}
	if l.checked == nil {
		l.checked = map[string][]legacyBuy{}
	}
	l.checked[stockID] = buys
	return buys, nil
}

// find 找出 d 的舊版合成買進。已經有連結的，或本來就沒有合成買進時是 nil。
func (l *legacyLots) find(ctx context.Context, d target, linked []linkedBuy) (*legacyBuy, error) {
	if !(d.shares > 0) {
		return nil, nil
	}
	for _, b := range linked {
		if b.Price == 0 && math.Abs(b.Shares-d.shares) < 0.001 {
			return nil, nil
		}
	}
	buys, err := l.buys(ctx, d.stockID)
	if err != nil || len(buys) == 0 {
		return nil, err
	}
	var matches []*legacyBuy
	for i := range buys {
		if buys[i].Date == d.date && math.Abs(buys[i].Shares-d.shares) < 0.001 {
			matches = append(matches, &buys[i])
		}
	}
	if len(matches) == 0 {
		return nil, l.reject("舊版股票股利合成紀錄無法歸屬至此股利", "請先整理後再試")
	}
	// 同一天有兩筆買進時，前面的檢查已經先拒絕。這裡保留 Node 的判斷，刪除前多擋一次。
	if len(matches) > 1 && l.action != batchAction {
		return nil, l.reject("同日有多筆無法區分的舊版股票股利合成紀錄", "請先整理後再試")
	}
	dividends, err := dbq.New(l.tx).DividendsCountUnlinked(ctx, dbq.DividendsCountUnlinkedParams{
		UserID: l.ownerID, StockID: d.stockID, Date: d.date, Shares: d.shares,
	})
	if err != nil {
		return nil, err
	}
	if len(matches) > 1 || dividends != 1 {
		reason := "同日有重複的舊版股票股利合成紀錄"
		if l.action == batchAction {
			reason = "同日有無法區分的舊版股票股利合成紀錄"
		}
		return nil, l.reject(reason, "請先整理重複股利紀錄")
	}
	return matches[0], nil
}

// linkedBuys 讀取這些股利連結的合成買進，依股利分組。
func linkedBuys(ctx context.Context, tx pgx.Tx, ownerID string, dividendIDs []string) (map[string][]linkedBuy, error) {
	rows, err := dbq.New(tx).DividendsLinkedBuys(ctx, dbq.DividendsLinkedBuysParams{UserID: ownerID, DividendIds: dividendIDs})
	if err != nil {
		return nil, err
	}
	out := map[string][]linkedBuy{}
	for _, b := range rows {
		id := value(b.LinkedDividendID)
		out[id] = append(out[id], b)
	}
	return out, nil
}

// attachedBuys 找出修改或刪除單筆股利時要一起處理的合成買進。
// 和批次刪除不同：同一檔股票只要有無法配對的舊資料，即使這筆股利只有現金也會拒絕。
func attachedBuys(ctx context.Context, tx pgx.Tx, ownerID string, d target, action string) (attachment, error) {
	lots := &legacyLots{tx: tx, ownerID: ownerID, action: action}
	if _, err := lots.buys(ctx, d.stockID); err != nil {
		return attachment{}, err
	}
	linked, err := linkedBuys(ctx, tx, ownerID, []string{d.id})
	if err != nil {
		return attachment{}, err
	}
	legacy, err := lots.find(ctx, d, linked[d.id])
	return attachment{linked[d.id], legacy}, err
}

func isDrip(b linkedBuy) bool { return strings.HasPrefix(value(b.Note), stocks.DripNotePrefix) }
