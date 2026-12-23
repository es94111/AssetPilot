// Package stockapi 是持股清單、股票設定與定期定額的 API。
//
// 定期定額要查股價，而 quotes 已經匯入 stocks，所以不能放在 stocks。費用、持股等規則仍在 stocks。
package stockapi

import (
	"cmp"
	"context"
	"errors"
	"math"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/ledger"
	"github.com/es94111/AssetPilot/server/internal/quotes"
	"github.com/es94111/AssetPilot/server/internal/stocks"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// Jobs 是定期定額。整個程式共用一份，用 Recurring 取得。
//
// 每天檢查一次、同一本共用帳本合併執行與稽核都由內嵌的 ledger.StockRecurring 負責，
// 所以自動觸發和手動執行的端點一定要用同一份：
//
//	jobs := stockapi.Recurring(d)
//	d.Access.Hooks.PersonalStockRecurring = jobs.Personal
//	d.Access.Hooks.LedgerStockRecurring = jobs.Ledger
type Jobs struct {
	*ledger.StockRecurring

	d        *core.Deps
	quotes   *quotes.Service
	holidays *holidays
}

// Recurring 取得共用的定期定額。這裡不會掛上 Hooks，由背景工作的套件決定何時接手。
func Recurring(d *core.Deps) *Jobs {
	return core.Shared(d, func(d *core.Deps) *Jobs {
		j := &Jobs{d: d, quotes: quotes.From(d), holidays: &holidays{d: d}}
		j.StockRecurring = d.Ledger.StockRecurring(j.Process, j.DuePlans)
		return j
	})
}

// DuePlans 對應 getDueStockRecurringPlanIds：今天以前到期、啟用中的計畫，型別是 ledger.DueStockPlansFunc。
func (j *Jobs) DuePlans(ctx context.Context, ownerID, timezone string) ([]string, error) {
	today, err := usertime.Today(j.d.Now(), cmp.Or(timezone, usertime.Taipei))
	if err != nil {
		return nil, err
	}
	return j.duePlans(ctx, ownerID, today)
}

func (j *Jobs) duePlans(ctx context.Context, ownerID, today string) ([]string, error) {
	rows, err := dbq.New(j.d.Store.Pool).StockAPIDuePlans(ctx, ownerID)
	if err != nil {
		return nil, err
	}
	due := []string{}
	for _, p := range rows {
		if day := scheduled(p.LastGenerated, p.Frequency, p.StartDate); day != "" && day <= today {
			due = append(due, p.ID)
		}
	}
	return due, nil
}

// scheduled 對應 getScheduledDate：計畫的下一期，還沒處理過時就是起始日。
func scheduled(last, frequency, start string) string {
	if last == "" {
		return start
	}
	return nextDate(last, frequency, start)
}

// Process 對應 processStockRecurringForUser：把 ownerID 到期的計畫逐期補到今天，型別是 ledger.StockRecurringFunc。
//
// 會對外查詢股價，不能在交易裡呼叫。每一期各用一個交易，中途失敗時已經入帳的期數會保留，
// 下次從停下的那一期繼續。同時執行好幾次，每一期也只會入帳一次。
func (j *Jobs) Process(ctx context.Context, ownerID, timezone string) (ledger.StockResult, error) {
	r := run{Jobs: j, ownerID: ownerID, now: j.d.NowMS()}
	var err error
	if r.today, err = usertime.Today(j.d.Now(), cmp.Or(timezone, usertime.Taipei)); err != nil {
		return r.result, err
	}
	due, err := j.duePlans(ctx, ownerID, r.today)
	if err != nil || len(due) == 0 {
		return r.result, err
	}
	if r.closed, err = j.holidays.load(ctx); err != nil {
		return r.result, err
	}
	for _, id := range due {
		for more := true; more; {
			if more, err = r.period(ctx, id); err != nil {
				return r.result, err
			}
		}
	}
	return r.result, nil
}

// run 是一次處理共用的內容。today 和 now 在開始時決定，中途跨日不會改變。
type run struct {
	*Jobs
	ownerID, today string
	now            int64
	closed         map[string]bool // 台股休市日
	result         ledger.StockResult
}

// plan 讀取計畫、股票與帳戶現在的內容。計畫已停用或刪除時是 pgx.ErrNoRows。
func (r *run) plan(ctx context.Context, db dbq.DBTX, id string) (dbq.StockAPIPlanRow, error) {
	p, err := dbq.New(db).StockAPIPlan(ctx, dbq.StockAPIPlanParams{ID: id, UserID: r.ownerID})
	for _, n := range []*float64{&p.Amount, &p.Shares, &p.Price} {
		*n = finite(*n) // NaN 和自己不相等，會讓前後兩次的比較永遠不同
	}
	return p, err
}

// entry 是一期算好的內容，等上鎖後確認 plan 沒有改變才寫入。
type entry struct {
	planID        string
	plan          dbq.StockAPIPlanRow
	day, actual   string  // 排程日與實際的交易日
	price, shares float64 // 帳戶已經刪除時都是 0，只跳過這一期
}

// period 處理計畫的下一期，回傳 true 代表還要繼續看下一期。
//
// 查股價可能要等好幾秒，所以先不上鎖查價，再上鎖重讀一次。計畫、股票或帳戶在這段時間有任何改變，
// 剛才的股數和價格就可能不對，放棄這次的結果並依新的內容重來。
func (r *run) period(ctx context.Context, id string) (more bool, err error) {
	e, err := r.prepare(ctx, id)
	if err != nil || e == nil {
		return false, err
	}
	if !e.plan.AccountMissing && !(e.price > 0) { // 停在這一期，下次再試
		r.count(false, e.actual != e.day)
		return false, nil
	}
	generated, changed, err := r.save(ctx, *e)
	if err != nil {
		return false, err
	}
	if !changed {
		r.count(generated, e.actual != e.day)
	}
	return true, nil
}

// prepare 找出下一期並查價，不上鎖。計畫已停用、刪除、還沒到交易日，或當天的收盤價還沒公布時回傳 nil，
// 這些都不算略過，等下次檢查。查不到股價時 price 是 0。
func (r *run) prepare(ctx context.Context, id string) (*entry, error) {
	plan, err := r.plan(ctx, r.d.Store.Pool, id)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	e := entry{planID: id, plan: plan, day: scheduled(plan.LastGenerated, plan.Frequency, plan.StartDate)}
	if e.actual = e.day; e.day == "" || e.day > r.today {
		return nil, nil
	}
	if plan.AccountMissing { // 不管有沒有開市都直接跳過
		return &e, nil
	}
	market := stocks.NormalizeMarket(plan.Market)
	if market == stocks.US {
		e.actual = usTradingDay(e.day)
	} else {
		e.actual = twTradingDay(e.day, r.closed)
	}
	if e.actual > r.today {
		return nil, nil
	}
	if plan.Symbol == "" { // 股票已經刪除
		return &e, nil
	}
	if market == stocks.US && e.actual >= r.utcToday() {
		return nil, nil
	}
	first, ok, err := r.closing(ctx, plan.Symbol, market, e.actual)
	if ctx.Err() != nil {
		return nil, ctx.Err() // 被中斷不等於查不到股價
	}
	switch {
	case err != nil: // 不用目前的價格代替，留到下次再試
		r.d.Log.Warn("定期定額的股價查詢失敗", "recurringId", id, "date", e.actual, "err", err)
		return &e, nil
	case ok:
		e.actual, e.price = first.Date, first.Close
	case e.actual == r.today:
		return nil, nil
	default:
		return &e, nil
	}
	amount := plan.Amount
	if !(amount > 0) { // 舊版的計畫存股數與單價
		amount = plan.Shares * plan.Price
	}
	e.shares = stocks.SharesForAmount(amount, e.price, market)
	return &e, nil
}

// save 上鎖後確認內容沒有改變才寫入。changed 為 true 時什麼都沒有寫。
func (r *run) save(ctx context.Context, e entry) (generated, changed bool, err error) {
	trade := ids.New()
	err = r.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		generated, changed = false, false
		if err := store.LockOwner(ctx, tx, "stocks", r.ownerID); err != nil {
			return err
		}
		if err := dbq.New(tx).StockAPILockPlan(ctx, dbq.StockAPILockPlanParams{ID: e.planID, UserID: r.ownerID}); err != nil {
			return err
		}
		current, err := r.plan(ctx, tx, e.planID)
		if errors.Is(err, pgx.ErrNoRows) || err == nil && current != e.plan {
			changed = true
			return nil
		}
		if err == nil {
			generated, err = r.write(ctx, tx, e, trade)
		}
		return err
	})
	return generated, changed, err
}

// write 新增買進並把計畫推進到這一期。只能由 save 在上鎖並確認後呼叫。
func (r *run) write(ctx context.Context, tx pgx.Tx, e entry, trade string) (generated bool, err error) {
	q, market := dbq.New(tx), stocks.NormalizeMarket(e.plan.Market)
	if stocks.ValidShares(e.shares, market) { // 不足一股時不入帳，但這一期算處理過了
		settings, err := stocks.LoadSettings(ctx, tx, r.ownerID)
		if err != nil {
			return false, err
		}
		fee, remark := stocks.CalcFee(e.shares*e.price, e.shares, settings, market), e.note()
		rows, err := q.StockAPIInsertPeriod(ctx, dbq.StockAPIInsertPeriodParams{
			ID: trade, UserID: r.ownerID, StockID: e.plan.StockID, Date: e.actual, Shares: e.shares, Price: e.price, Fee: &fee,
			AccountID: &e.plan.AccountID, Note: &remark, CreatedAt: &r.now, RecurringPlanID: &e.planID, PeriodStartDate: &e.day,
		})
		if err != nil {
			return false, err
		}
		generated = rows > 0
	}
	return generated, q.StockAPIAdvancePlan(ctx, dbq.StockAPIAdvancePlanParams{
		ID: e.planID, UserID: r.ownerID, LastGenerated: &e.day, UpdatedAt: &r.now,
	})
}

func (e entry) note() string {
	parts := []string{"定期定額自動"}
	if e.plan.Note != "" {
		parts = []string{e.plan.Note, "定期定額自動"}
	}
	if e.actual != e.day {
		parts = append(parts, "原排程 "+e.day+" 順延")
	}
	return strings.Join(parts, " | ")
}

func (r *run) count(generated, postponed bool) {
	if generated {
		r.result.Generated++
	} else {
		r.result.Skipped++
	}
	if postponed {
		r.result.Postponed++
	}
}

// usCloseDays 是美股往後查幾天的收盤價。休市日的推算不含臨時休市，所以多看幾天。
const usCloseDays = 10

// closing 對應 resolveStockPrice：from 起第一個交易日的日期與收盤價，還沒有收盤價時 ok 是 false。
// 不能改用股票目前的價格，那是別天的價格。
func (r *run) closing(ctx context.Context, symbol, market, from string) (first quotes.ClosePoint, ok bool, err error) {
	if market != stocks.US {
		return r.quotes.FirstClose(ctx, symbol, from, r.today)
	}
	day, err := time.Parse(time.DateOnly, from)
	if err != nil {
		return first, false, nil // 舊版留下的 2026-02-31
	}
	points, err := r.quotes.USCloseRange(ctx, symbol, from, min(day.AddDate(0, 0, usCloseDays).Format(time.DateOnly), r.today))
	for _, p := range points {
		if p.Date >= from && p.Date <= r.today && p.Date < r.utcToday() { // 盤中也查得到當天的價格，但還不是收盤價
			return p, true, nil
		}
	}
	return first, false, err
}

// utcToday 是現在的 UTC 日期。UTC 換日時紐約已經收盤，早於這一天的美股才有收盤價。
func (r *run) utcToday() string { return time.UnixMilli(r.now).UTC().Format(time.DateOnly) }

func finite(x float64) float64 {
	if math.IsNaN(x) || math.IsInf(x, 0) {
		return 0
	}
	return x
}
