package quoteapi

import (
	"context"
	"errors"
	"fmt"
	"math"
	"sync/atomic"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/quotes"
	"github.com/es94111/AssetPilot/server/internal/stocks"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/textx"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

const (
	defaultInterval = 10               // 分鐘
	checkCooldown   = 30 * time.Second // 對應 USER_TRIGGER_CHECK_COOLDOWN_MS
	// updateLock 搭配 LockOwner 使用，所有執行個體共用一把。
	updateLock = "stock-price-update"
)

// Updater 對應 lib/stockPriceUpdater.ts：抓所有使用者持股的最新價並寫回 current_price。
// 整個程式共用一份，用 Prices 取得。
type Updater struct {
	d       *core.Deps
	quotes  *quotes.Service
	running atomic.Bool
	checked atomic.Int64 // 上次因使用者操作而檢查的時間（毫秒）
}

// Prices 取得共用的股價更新工作。
func Prices(d *core.Deps) *Updater {
	return core.Shared(d, func(d *core.Deps) *Updater { return &Updater{d: d, quotes: quotes.From(d)} })
}

// Summary 是一次更新的結果，也是手動更新的回應。
type Summary struct {
	Status         string `json:"status"` // completed、already_running 或 failed
	UpdatedSymbols int    `json:"updatedSymbols"`
	UpdatedRows    int64  `json:"updatedRows"`
	Failed         int    `json:"failed"`
	TotalSymbols   int    `json:"totalSymbols,omitzero"`
	Reason         string `json:"reason,omitzero"`
}

// Auto 對應 checkAndRunStockPriceUpdateOnUserRequest，在使用者操作後於背景呼叫：
//
//	d.Tasks.Go("stock-price", quoteapi.Prices(d).Auto)
//
// ASSETPILOT_GO_JOBS 沒有列出 stock-price 時由 Node 執行，這裡直接結束。
// 其餘條件也都自己檢查：30 秒內只看一次、管理員有開啟、在交易時段內、距離上次夠久。
func (u *Updater) Auto(ctx context.Context) error {
	if !config.GoRuns(u.d.Env, config.JobStockPrice) {
		return nil
	}
	now, last := u.d.NowMS(), u.checked.Load()
	if now-last < checkCooldown.Milliseconds() || !u.checked.CompareAndSwap(last, now) {
		return nil
	}
	if !u.running.CompareAndSwap(false, true) {
		return nil
	}
	defer u.running.Store(false)
	started := u.d.Now()
	due, err := u.claim(ctx, started)
	if err != nil || !due {
		return err
	}
	if out := u.update(ctx, started, "使用者操作"); out.Status == "failed" {
		return errors.New(out.Reason)
	}
	return nil
}

// claim 判斷現在該不該更新，該更新就先記下開始時間再回傳 true。
//
// Node 是更新完才寫 last_run。這裡提前寫，另一個執行個體或剛切換過來的 Node
// 看到時間還很近就不會重複執行。失敗時 Node 也會寫入同樣的時間，所以下次執行的時間不變。
func (u *Updater) claim(ctx context.Context, now time.Time) (due bool, err error) {
	if !tradingHours(now) {
		return false, nil
	}
	err = u.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		due = false
		if err := store.LockOwner(ctx, tx, updateLock, "all"); err != nil {
			return err
		}
		q := dbq.New(tx)
		row, err := q.QuotesSchedule(ctx)
		if errors.Is(err, pgx.ErrNoRows) {
			return nil
		}
		if err != nil {
			return err
		}
		if row.StockAutoUpdateEnabled != nil && *row.StockAutoUpdateEnabled == 0 {
			return nil
		}
		interval, last := int64(defaultInterval), int64(0)
		if row.StockAutoUpdateIntervalMin != nil {
			interval = min(1440, max(1, *row.StockAutoUpdateIntervalMin))
		}
		if row.StockAutoUpdateLastRun != nil {
			last = *row.StockAutoUpdateLastRun
		}
		ms := now.UnixMilli()
		if ms-last < interval*time.Minute.Milliseconds() {
			return nil
		}
		due = true
		return q.QuotesClaimRun(ctx, &ms)
	})
	return due && err == nil, err
}

// tradingHours 對應 isWithinTradingWindow。台股 09:00～14:00，美股 09:30～16:00，都是當地時間的平日。
func tradingHours(now time.Time) bool {
	within := func(zone string, from, to int) bool {
		p, err := usertime.Parts(now, zone)
		minutes := p.Hour*60 + p.Minute
		return err == nil && p.Weekday >= 1 && p.Weekday <= 5 && minutes >= from && minutes <= to
	}
	return within("Asia/Taipei", 9*60, 14*60) || within("America/New_York", 9*60+30, 16*60)
}

// Run 對應 runStockPriceUpdate，立刻更新一次，不檢查交易時段與間隔。by 會寫進摘要。
// 會對外連線很多次，不能在交易裡呼叫。
func (u *Updater) Run(ctx context.Context, by string) Summary {
	if !u.running.CompareAndSwap(false, true) {
		return Summary{Status: "already_running"}
	}
	defer u.running.Store(false)
	return u.update(ctx, u.d.Now(), by)
}

func (u *Updater) update(ctx context.Context, started time.Time, by string) Summary {
	out, text, err := u.refresh(ctx, started, by)
	if err == nil {
		err = u.finish(ctx, started, text)
	}
	if err != nil {
		out = Summary{Status: "failed", Reason: err.Error()}
		err = u.finish(ctx, started, fmt.Sprintf("%s %s：更新失敗 — %v", usertime.ISO(u.d.Now()), by, err))
		if err != nil {
			u.d.Log.Error("無法寫入股價更新的結果", "err", err)
		}
	}
	return out
}

func (u *Updater) finish(ctx context.Context, started time.Time, summary string) error {
	ms := started.UnixMilli()
	summary = textx.Slice(summary, 500)
	ctx = context.WithoutCancel(ctx) // 關機時中斷的更新也要留下結果
	return dbq.New(u.d.Store.Pool).QuotesFinishRun(ctx, dbq.QuotesFinishRunParams{StartedAt: &ms, Summary: &summary})
}

type holding struct{ market, symbol string }

// refresh 先抓完所有股價再寫入。同一檔股票不管幾個人持有都只抓一次。
func (u *Updater) refresh(ctx context.Context, started time.Time, by string) (Summary, string, error) {
	db := dbq.New(u.d.Store.Pool)
	rows, err := db.QuotesActiveSymbols(ctx)
	if err != nil {
		return Summary{}, "", err
	}
	var items []holding
	for _, row := range rows {
		item := holding{stocks.TW, textx.Trim(row.Symbol)}
		if row.Market != nil {
			item.market = stocks.NormalizeMarket(*row.Market)
		}
		if item.symbol != "" {
			items = append(items, item)
		}
	}
	out := Summary{Status: "completed", TotalSymbols: len(items)}
	if len(items) == 0 {
		return out, fmt.Sprintf("%s %s：無持股可更新", usertime.ISO(u.d.Now()), by), nil
	}
	prices := map[holding]float64{} // 去掉前後空白後可能重複，每檔只寫一次
	for _, f := range quotes.FetchAll(ctx, items, concurrency(u.d.Env), u.price) {
		if f.Err != nil || f.Value <= 0 {
			out.Failed++
			continue
		}
		prices[f.Item] = f.Value
		out.UpdatedSymbols++
	}
	if err := ctx.Err(); err != nil {
		return Summary{}, "", err
	}
	finished, ms := usertime.ISO(u.d.Now()), started.UnixMilli()
	arg := dbq.QuotesUpdateMarketPricesParams{UpdatedAt: &ms}
	for item, price := range prices {
		arg.Markets, arg.Symbols, arg.Prices = append(arg.Markets, item.market), append(arg.Symbols, item.symbol), append(arg.Prices, price)
	}
	if len(prices) > 0 {
		// 股價直接覆寫，不必先讀舊值，所以不用擁有者的鎖。同時修改同一檔股票時由資料列的鎖排隊。
		if err := u.d.Store.InTx(ctx, func(tx pgx.Tx) error {
			var err error
			out.UpdatedRows, err = dbq.New(tx).QuotesUpdateMarketPrices(ctx, arg)
			return err
		}); err != nil {
			return Summary{}, "", err
		}
	}
	failed := ""
	if out.Failed > 0 {
		failed = fmt.Sprintf("，失敗 %d 檔", out.Failed)
	}
	return out, fmt.Sprintf("%s %s：更新 %d/%d 檔（%d 筆持股）%s（完成於 %s）",
		usertime.ISO(u.d.Now()), by, out.UpdatedSymbols, len(items), out.UpdatedRows, failed, finished), nil
}

func (u *Updater) price(ctx context.Context, item holding) (float64, error) {
	if item.market == stocks.US {
		q, err := u.quotes.USQuote(ctx, item.symbol)
		return q.Price, err
	}
	if q := u.quotes.Taiwan(ctx, item.symbol); q != nil {
		return q.Price, nil
	}
	return 0, nil
}

// concurrency 對應 resolveConcurrency：TWSE_MAX_CONCURRENCY 限制在 1～20，看不懂時是 5。
func concurrency(env config.Env) int {
	value, ok := env.Lookup("TWSE_MAX_CONCURRENCY")
	n := jsin.Number(value)
	if !ok || math.IsNaN(n) || math.IsInf(n, 0) {
		return quotes.DefaultLimit
	}
	return int(min(20, max(1, math.Floor(n))))
}
