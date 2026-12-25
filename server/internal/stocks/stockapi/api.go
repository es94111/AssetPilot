package stockapi

import (
	"context"
	"errors"
	"net/http"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/recurring"
	"github.com/es94111/AssetPilot/server/internal/stocks"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

const maxBody = 10 << 20 // 和入口的上限相同

type handlers struct {
	d    *core.Deps
	jobs *Jobs
	days *dayQuotes
}

// Register 登記持股、股票設定與定期定額的 API，群組名稱 stocks。
func Register(rt *httpapi.Router, d *core.Deps) {
	h := handlers{d, Recurring(d), newDays(d)}
	const group, stock, plan = "stocks", "/api/stocks/{id}", "/api/stock-recurring/{id}"
	rt.API(group, "GET /api/stocks", d.Access.User(h.list))
	rt.API(group, "POST /api/stocks", d.Access.LedgerWrite(h.create))
	rt.API(group, "PUT "+stock, d.Access.LedgerWrite(h.update))
	rt.API(group, "DELETE "+stock, d.Access.LedgerWrite(h.remove))
	rt.API(group, "POST /api/stocks/cleanup", d.Access.LedgerWrite(h.cleanup))
	rt.API(group, "GET /api/stock-settings", d.Access.User(h.settings))
	rt.API(group, "PUT /api/stock-settings", d.Access.LedgerWrite(h.saveSettings))
	rt.API(group, "GET /api/stock-recurring", d.Access.User(h.plans))
	rt.API(group, "POST /api/stock-recurring", d.Access.LedgerWrite(h.createPlan))
	rt.API(group, "PUT "+plan, d.Access.LedgerWrite(h.updatePlan))
	rt.API(group, "DELETE "+plan, d.Access.LedgerWrite(h.removePlan))
	rt.API(group, "PATCH "+plan+"/toggle", d.Access.LedgerWrite(h.togglePlan))
	rt.API(group, "POST /api/stock-recurring/process", d.Access.LedgerWrite(h.process))

	apitoken.BindLedger(rt, d, "POST /api/stocks/cleanup", h.cleanup, apitoken.InvestmentsWrite, apitoken.BatchWrite)
	apitoken.BindLedger(rt, d, "POST /api/stock-recurring/process", h.process, apitoken.InvestmentsWrite, apitoken.BatchWrite)
	apitoken.BindLedger(rt, d, "GET /api/stocks", h.list, apitoken.InvestmentsRead)
	apitoken.BindLedger(rt, d, "POST /api/stocks", h.create, apitoken.InvestmentsWrite)
	apitoken.BindLedger(rt, d, "PUT /api/stocks/{id}", h.update, apitoken.InvestmentsWrite)
	apitoken.BindLedger(rt, d, "DELETE /api/stocks/{id}", h.remove, apitoken.InvestmentsWrite, apitoken.BatchWrite)
	apitoken.BindLedger(rt, d, "GET /api/stock-settings", h.settings, apitoken.InvestmentsRead)
	apitoken.BindLedger(rt, d, "PUT /api/stock-settings", h.saveSettings, apitoken.InvestmentsWrite)
	apitoken.BindLedger(rt, d, "GET /api/stock-recurring", h.plans, apitoken.InvestmentsRead)
	apitoken.BindLedger(rt, d, "POST /api/stock-recurring", h.createPlan, apitoken.InvestmentsWrite)
	apitoken.BindLedger(rt, d, "PUT /api/stock-recurring/{id}", h.updatePlan, apitoken.InvestmentsWrite)
	apitoken.BindLedger(rt, d, "DELETE /api/stock-recurring/{id}", h.removePlan, apitoken.InvestmentsWrite)
	apitoken.BindLedger(rt, d, "PATCH /api/stock-recurring/{id}/toggle", h.togglePlan, apitoken.InvestmentsWrite)
}

type done struct {
	OK bool `json:"ok"`
}

func badRequest(message string) error { return httpapi.Reject(http.StatusBadRequest, message) }

// locked 在交易裡先拿到 stocks 鎖才執行 fn。刪除帳戶也用這一把，所以 fn 裡檢查過的股票與帳戶不會中途消失。
func (h handlers) locked(ctx context.Context, id auth.Identity, fn func(pgx.Tx, *dbq.Queries) error) error {
	return h.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		if err := store.LockOwner(ctx, tx, "stocks", id.OwnerID); err != nil {
			return err
		}
		return fn(tx, dbq.New(tx))
	})
}

func (h handlers) settings(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	s, err := stocks.LoadSettings(r.Context(), h.d.Store.Pool, id.OwnerID)
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, s)
}

func (h handlers) saveSettings(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ctx, body := r.Context(), jsin.Read(r.Body, maxBody)
	var s stocks.Settings
	err := h.locked(ctx, id, func(tx pgx.Tx, q *dbq.Queries) error {
		current, err := stocks.LoadSettings(ctx, tx, id.OwnerID)
		if err != nil {
			return err
		}
		s, err = stocks.NormalizeSettings(body, current)
		if message, ok := errors.AsType[stocks.InputError](err); ok {
			return badRequest(message.Error())
		}
		if err != nil {
			return err
		}
		lot, odd, least, now := int64(s.FeeMinLot), int64(s.FeeMinOdd), int64(s.SellTaxMin), h.d.NowMS()
		return q.StockAPISaveSettings(ctx, dbq.StockAPISaveSettingsParams{
			UserID: id.OwnerID, FeeRate: &s.FeeRate, FeeDiscount: &s.FeeDiscount, FeeMinLot: &lot, FeeMinOdd: &odd,
			SellTaxRateStock: &s.SellTaxRateStock, SellTaxRateEtf: &s.SellTaxRateETF, SellTaxRateWarrant: &s.SellTaxRateWarrant,
			SellTaxMin: &least, UpdatedAt: &now,
		})
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, s)
}

func (h handlers) plans(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	today, err := usertime.Today(h.d.Now(), id.Timezone)
	if err != nil {
		return nil, err
	}
	rows, err := h.d.Store.Pool.Query(r.Context(), `SELECT sr.*, s.symbol, s.name AS stock_name, s.market, s.currency
		FROM stock_recurring sr LEFT JOIN stocks s ON sr.stock_id = s.id AND s.user_id = sr.user_id
		WHERE sr.user_id = $1 ORDER BY sr.start_date DESC, sr.created_at DESC`, id.OwnerID)
	if err != nil {
		return nil, err
	}
	out, err := pgx.CollectRows(rows, readObject)
	if err != nil {
		return nil, err
	}
	for i := range out {
		p := &out[i]
		for name, fallback := range map[string]string{"market": stocks.TW, "currency": "TWD"} {
			if v, _ := p.values[name].(string); v == "" {
				p.values[name] = fallback
			}
		}
		p.set("stockId", p.values["stock_id"])
		p.set("accountId", p.values["account_id"])
		p.set("startDate", p.values["start_date"])
		p.set("isActive", number(p.values["is_active"]) != 0)
		p.set("lastGenerated", p.values["last_generated"])
		p.set("stockName", p.values["stock_name"])
	}
	if err := addStops(r.Context(), h.d.Store.Pool, id.OwnerID, today, out); err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, out)
}

// planForm 是新增與修改定期定額共用的欄位。
type planForm struct {
	stockID, frequency, start, accountID, note string
	amount                                     float64
}

// readPlan 檢查欄位格式，任何一個不對都是同一個錯誤。
func readPlan(body jsin.Body) (planForm, error) {
	f := planForm{
		stockID: text(body["stockId"]), start: usertime.NormalizeDate(text(body["startDate"])),
		accountID: text(body["accountId"]), note: text(body["note"]), amount: jsin.Number(body["amount"]),
	}
	f.frequency, _ = body["frequency"].(string)
	switch f.frequency {
	case "daily", "weekly", "monthly", "yearly":
		if f.stockID != "" && f.start != "" && f.amount > 0 && finite(f.amount) == f.amount {
			return f, nil
		}
	}
	return f, badRequest("欄位格式不正確")
}

// check 確認股票與帳戶屬於這本帳本，要在上鎖後呼叫。
func (f planForm) check(ctx context.Context, q *dbq.Queries, ownerID string) error {
	found, err := q.StockAPIPlanTargets(ctx, dbq.StockAPIPlanTargetsParams{StockID: f.stockID, AccountID: f.accountID, UserID: ownerID})
	switch {
	case err != nil:
		return err
	case !found.Stock:
		return badRequest("股票不存在")
	case !found.Account:
		return badRequest("帳戶不存在或無權限")
	}
	return nil
}

func (h handlers) togglePlan(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ctx, planID, active := r.Context(), r.PathValue("id"), false
	err := h.locked(ctx, id, func(_ pgx.Tx, q *dbq.Queries) error {
		old, err := q.StockAPIPlanActive(ctx, dbq.StockAPIPlanActiveParams{ID: planID, UserID: id.OwnerID})
		if errors.Is(err, pgx.ErrNoRows) {
			return httpapi.Reject(http.StatusNotFound, noPlan)
		}
		if err != nil {
			return err
		}
		active = old == nil || *old == 0
		p, err := q.StockAPIPlanProgress(ctx, dbq.StockAPIPlanProgressParams{ID: planID, UserID: id.OwnerID})
		if err != nil {
			return err
		}
		now, next, progress := h.d.NowMS(), int64(0), p.LastGenerated
		if active {
			next = 1
			today, err := usertime.Today(h.d.Now(), id.Timezone)
			if err != nil {
				return err
			}
			// 暫停期間不補買，今天這一期照常。
			skipped := recurring.SkipBefore(today, scheduled(p.LastPeriod, p.Frequency, p.StartDate),
				func(period string) string { return nextDate(period, p.Frequency, p.StartDate) })
			switch {
			case skipped != "":
				progress = &skipped
			case progress != nil && *progress == "": // 舊資料的空字串，和 Node 一樣改存 NULL
				progress = nil
			}
		}
		return q.StockAPISetPlanActive(ctx, dbq.StockAPISetPlanActiveParams{ID: planID, UserID: id.OwnerID, IsActive: &next, LastGenerated: progress, UpdatedAt: &now})
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, struct {
		IsActive bool `json:"isActive"`
	}{active})
}

// process 立即處理到期的計畫。使用者離開頁面後仍會做完，和 Node 相同。
func (h handlers) process(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ctx := context.WithoutCancel(r.Context())
	run := func() (any, error) { return h.jobs.Process(ctx, id.OwnerID, id.Timezone) }
	if id.Ledger != nil && id.Ledger.Shared {
		run = func() (any, error) {
			return h.jobs.ProcessLedger(ctx, id.OwnerID, id.Timezone, access.LedgerActor{
				LedgerID: id.Ledger.ID, ActorID: id.ActorID, Email: id.Email, Role: id.Ledger.Role,
			})
		}
	}
	result, err := run()
	if store.IsUnavailable(err) {
		return nil, err // 資料庫連不上時由外層統一回 503
	}
	if err != nil {
		h.d.Log.Error("定期定額處理失敗", "err", err)
		return nil, httpapi.Reject(http.StatusInternalServerError, "排程處理失敗")
	}
	return httpapi.JSON(http.StatusOK, result)
}
