package stocks

import (
	"cmp"
	"context"
	"errors"
	"slices"

	"github.com/cockroachdb/apd/v3"
	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
)

// 這個檔案的檢查都接受呼叫端的 pgx.Tx。檢查後還要寫入時，必須先在同一個交易裡
// 呼叫 store.LockOwner(ctx, tx, "stocks", ownerID)，否則兩個請求會看到同一批還沒賣出的股票。

// SharesAtDate 對應 getSharesAtDate：到 date 當天結束為止的持股。
func SharesAtDate(ctx context.Context, db dbq.DBTX, ownerID, stockID, date string) (float64, error) {
	return dbq.New(db).StockTradesSharesAt(ctx, dbq.StockTradesSharesAtParams{UserID: ownerID, StockID: stockID, Date: date})
}

// HoldingChange 是即將寫入的一筆買進或賣出。
type HoldingChange struct {
	StockID string
	Date    string
	Type    string // buy 或 sell
	Shares  float64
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

// FindWorsenedHolding 對應 lib/stockHoldings.ts 的 findWorsenedHolding：拿掉 removed、加入 added 之後，
// 找出第一個「收盤持股是負的，而且比變更前更少」的日子，沒有時是 nil。
//
// 新增、修改、刪除交易與股利都用這個規則：
//   - 只看每天收盤，同一天的買賣可以相抵，和先進先出一致，不看輸入的先後。
//   - 逐日比較，之後的買進不能掩蓋中途的負持股。
//   - 原本就是負的日子只要沒有更糟就放行，舊帳才能一筆一筆慢慢修好。
//
// 股數一直用 PostgreSQL 的 NUMERIC，美股零股不會有浮點數誤差。
func FindWorsenedHolding(ctx context.Context, db dbq.DBTX, ownerID string, stockIDs, removed []string, added []HoldingChange) (*WorsenedHolding, error) {
	ids, dates, types, shares := make([]string, len(added)), make([]string, len(added)), make([]string, len(added)), make([]string, len(added))
	for i, a := range added {
		ids[i], dates[i], types[i], shares[i] = a.StockID, a.Date, a.Type, jsText(a.Shares)
	}
	var w WorsenedHolding
	err := db.QueryRow(ctx, `WITH trades AS (
			SELECT id, stock_id, date, CASE WHEN type = 'buy' THEN shares ELSE -shares END AS delta FROM stock_transactions
			WHERE user_id = $1 AND stock_id = ANY($2::text[])
		), changes AS (
			SELECT stock_id, date, delta AS old, CASE WHEN id = ANY($3::text[]) THEN 0 ELSE delta END AS new FROM trades
			UNION ALL
			SELECT stock_id, date, 0, CASE WHEN type = 'buy' THEN shares::numeric ELSE -shares::numeric END
			FROM unnest($4::text[], $5::text[], $6::text[], $7::text[]) AS added(stock_id, date, type, shares)
		), holdings AS (
			SELECT stock_id, date, SUM(SUM(old)) OVER closing AS before, SUM(SUM(new)) OVER closing AS after
			FROM changes GROUP BY stock_id, date WINDOW closing AS (PARTITION BY stock_id ORDER BY date)
		)
		SELECT date, after::float8 FROM holdings WHERE after < 0 AND after < before ORDER BY date, stock_id LIMIT 1`,
		ownerID, stockIDs, append([]string{}, removed...), ids, dates, types, shares).Scan(&w.Date, &w.Shares) // removed 是 nil 時會變成 NULL
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	return &w, nil
}

// Chain 是持股檢查的結果。OK 為 false 時，ConflictDate 是第一個變成負數的日期。
type Chain struct {
	OK             bool
	ConflictDate   string
	ExpectedShares float64
}

// Message 組出 Node 的錯誤文字。action 是開頭，例如「此交易」得到
// 「此交易會造成 2026-01-06 持有量為負 (預期 -100 股)」。
func (c Chain) Message(action string) string {
	return action + "會造成 " + c.ConflictDate + " 持有量為負 (預期 " + jsText(c.ExpectedShares) + " 股)"
}

// ValidateTrade 對應 validateChainConstraint：新增或改成這筆交易後，之後每一筆交易的持股都不可為負。
// 修改時 excludeID 傳原本的交易，新增時留空。
//
// 用十進位累計。浮點數的 0.3 - 0.1 - 0.1 - 0.1 會小於 0，剛好賣完的美股零股會被擋下。
func ValidateTrade(ctx context.Context, db dbq.DBTX, ownerID, stockID, date, tradeType string, shares float64, excludeID string) (Chain, error) {
	q := dbq.New(db)
	held, err := q.StockTradesSharesAt(ctx, dbq.StockTradesSharesAtParams{UserID: ownerID, StockID: stockID, Date: date, ExcludeID: excludeID})
	if err != nil {
		return Chain{}, err
	}
	var c calc
	total := decimal(held)
	apply := func(tradeType string, shares float64) {
		if tradeType == "buy" {
			total = c.add(total, decimal(shares))
		} else {
			total = c.sub(total, decimal(shares))
		}
	}
	if apply(tradeType, shares); total.Sign() < 0 {
		return Chain{ConflictDate: date, ExpectedShares: number(total)}, c.err
	}
	later, err := q.StockTradesAfter(ctx, dbq.StockTradesAfterParams{UserID: ownerID, StockID: stockID, Date: date, ExcludeID: excludeID})
	if err != nil {
		return Chain{}, err
	}
	for _, t := range later {
		if apply(t.Type, t.Shares); total.Sign() < 0 {
			return Chain{ConflictDate: t.Date, ExpectedShares: number(total)}, c.err
		}
	}
	return Chain{OK: true}, c.err
}

// ChainEntry 對應 StockTransactionChainEntry。CreatedAt 是 nil 時排在同日的最後，和資料庫的排序相同。
type ChainEntry struct {
	ID        string
	Date      string
	Type      string // buy 或 sell
	Shares    float64
	CreatedAt *int64
}

// ValidateChainChanges 對應 validateStockTransactionChainChanges：
// 拿掉 removedIDs、加入 added 之後，依序逐筆檢查持股。股利的合成買進被修改或刪除時使用。
func ValidateChainChanges(ctx context.Context, db dbq.DBTX, ownerID, stockID string, removedIDs []string, added []ChainEntry) (Chain, error) {
	rows, err := dbq.New(db).StockTradesChain(ctx, dbq.StockTradesChainParams{
		UserID: ownerID, StockID: stockID, Removed: append([]string{}, removedIDs...), // nil 會變成 NULL，查不到任何資料
	})
	if err != nil {
		return Chain{}, err
	}
	entries := make([]ChainEntry, 0, len(rows)+len(added))
	for _, r := range rows {
		entries = append(entries, ChainEntry(r))
	}
	entries = append(entries, added...)
	slices.SortStableFunc(entries, func(a, b ChainEntry) int {
		return cmp.Or(cmp.Compare(a.Date, b.Date), compareCreated(a.CreatedAt, b.CreatedAt), cmp.Compare(a.ID, b.ID))
	})
	var c calc
	held := new(apd.Decimal)
	for _, e := range entries {
		if e.Type == "buy" {
			held = c.add(held, decimal(e.Shares))
		} else {
			held = c.sub(held, decimal(e.Shares))
		}
		if c.err != nil {
			return Chain{}, c.err
		}
		if held.Sign() < 0 {
			return Chain{ConflictDate: e.Date, ExpectedShares: number(held)}, nil
		}
	}
	return Chain{OK: true}, nil
}

func compareCreated(a, b *int64) int {
	switch {
	case a == nil && b == nil:
		return 0
	case a == nil:
		return 1
	case b == nil:
		return -1
	}
	return cmp.Compare(*a, *b)
}
