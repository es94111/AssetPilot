// Package dividends 是股利紀錄的 API 與證交所、Yahoo 的除權息同步。
//
// 一筆股利最多會連帶兩筆合成買進：股票股利（單價 0）和股利再投資。三筆資料必須在同一個交易裡
// 一起寫入，所以其他套件要新增股利時請用 Insert，不要自己寫 stock_dividends。
package dividends

import (
	"cmp"
	"context"
	"errors"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/stocks"
)

// StockNotePrefix 是股票股利合成買進的備註開頭。股利再投資的開頭是 stocks.DripNotePrefix。
const StockNotePrefix = "[SYNTH] 股票股利配發"

// Clock 產生建立時間，每次至少比前一次晚一毫秒。
//
// 先進先出依 date、created_at、id 排序，而識別碼是隨機的。Go 連續寫兩筆常在同一毫秒內，
// 直接用目前時間會讓同一天的買進順序和成本變成隨機。同一個交易裡的所有寫入要共用一個 Clock，
// 並在 InTx 的函式裡面建立，交易重跑時才會重新開始。
type Clock struct {
	now  func() int64
	last int64
}

// NewClock 的 now 傳 d.NowMS。
func NewClock(now func() int64) *Clock { return &Clock{now: now} }

// Next 回傳下一筆的建立時間。
func (c *Clock) Next() int64 {
	c.last = max(c.now(), c.last+1)
	return c.last
}

// Buy 是合成買進中由呼叫端決定的內容。各 API 的備註格式與帳戶是空字串或 NULL 都不同，所以原樣寫入。
type Buy struct {
	ID        string // 空字串時產生新的
	AccountID *string
	Note      string
	// KeepTime 為 true 時原樣寫入 CreatedAt，包含 nil（NULL）；false 時由 Clock 產生。
	// 匯入檔案帶有排序時間、或修改既有股利時使用。
	KeepTime  bool
	CreatedAt *int64
}

// Record 是要新增的一筆股利。內容要先檢查過，再投資用 stocks.ValidateDrip 的結果。
type Record struct {
	ID          string // 空字串時產生新的
	StockID     string
	Date        string // YYYY-MM-DD
	Cash        float64
	StockShares float64     // 大於 0 時會寫入 StockBuy
	Drip        stocks.Drip // Reinvest 為 true 時會寫入 DripBuy
	AccountID   *string
	Note        string
	StockBuy    Buy
	DripBuy     Buy
}

// Saved 是寫入後的識別碼，沒有寫入的合成買進是空字串。
type Saved struct{ ID, StockBuyID, DripBuyID string }

// Insert 在呼叫端的交易裡寫入一筆股利和它的合成買進，依序是股利、股票股利、股利再投資。
//
// 要先用 store.LockOwner 取得 stocks 鎖，再確認股票存在。任何一筆失敗都要還原整個交易。
// clock 由同一個交易裡的所有寫入共用，見 Clock。
func Insert(ctx context.Context, tx pgx.Tx, ownerID string, r Record, clock *Clock) (Saved, error) {
	id, now := cmp.Or(r.ID, ids.New()), clock.Next()
	stock, drip := r.buys(clock)
	err := dbq.New(tx).DividendsInsert(ctx, dbq.DividendsInsertParams{
		ID: id, UserID: ownerID, StockID: r.StockID, Date: r.Date, CashDividend: &r.Cash, StockDividendShares: &r.StockShares,
		AccountID: r.AccountID, Note: &r.Note, CreatedAt: &now,
		Reinvest: r.reinvest(), ReinvestShares: &r.Drip.ReinvestShares, ReinvestPrice: &r.Drip.ReinvestPrice,
	})
	if err != nil {
		return Saved{}, err
	}
	saved := Saved{ID: id}
	if stock != nil {
		saved.StockBuyID = stock.ID
	}
	if drip != nil {
		saved.DripBuyID = drip.ID
	}
	return saved, r.insertBuys(ctx, tx, ownerID, id, stock, drip)
}

func (r *Record) reinvest() *int64 {
	var n int64
	if r.Drip.Reinvest {
		n = 1
	}
	return &n
}

// buys 決定兩筆合成買進的識別碼與建立時間，不需要的那一筆是 nil。
// 股票股利一定先取得時間，和 Node 寫入的順序相同。
func (r *Record) buys(clock *Clock) (stock, drip *Buy) {
	fill := func(b Buy) *Buy {
		if b.ID == "" {
			b.ID = ids.New()
		}
		if !b.KeepTime {
			b.CreatedAt = new(clock.Next())
		}
		return &b
	}
	if r.StockShares > 0 {
		stock = fill(r.StockBuy)
	}
	if r.Drip.Reinvest {
		drip = fill(r.DripBuy)
	}
	return stock, drip
}

func (r *Record) insertBuys(ctx context.Context, tx pgx.Tx, ownerID, dividendID string, stock, drip *Buy) error {
	insert := func(b *Buy, shares, price float64) error {
		if b == nil {
			return nil
		}
		return dbq.New(tx).DividendsInsertBuy(ctx, dbq.DividendsInsertBuyParams{
			ID: b.ID, UserID: ownerID, StockID: r.StockID, Date: r.Date, Shares: shares, Price: price,
			AccountID: b.AccountID, Note: &b.Note, CreatedAt: b.CreatedAt, LinkedDividendID: &dividendID,
		})
	}
	if err := insert(stock, r.StockShares, 0); err != nil {
		return err
	}
	return insert(drip, r.Drip.ReinvestShares, r.Drip.ReinvestPrice)
}

// LastBuyAccount 是這檔股票最近一次買進使用、而且還存在的帳戶，沒有時是空字串。
// 要把結果寫進資料庫時，先取得 accounts 與 stocks 鎖。
func LastBuyAccount(ctx context.Context, db dbq.DBTX, ownerID, stockID string) (string, error) {
	id, err := dbq.New(db).DividendsLastBuyAccount(ctx, dbq.DividendsLastBuyAccountParams{UserID: ownerID, StockID: stockID})
	if errors.Is(err, pgx.ErrNoRows) {
		return "", nil
	}
	return id, err
}
