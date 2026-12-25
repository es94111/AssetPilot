package accounts

import (
	"context"
	"math"
	"net/http"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/rates"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

const maxBody = 10 << 20 // 與入口的上限相同

type handlers struct{ d *core.Deps }

// Register 登記帳戶、信用卡還款與還款計畫。匯出和匯入由其他套件登記。
func Register(rt *httpapi.Router, d *core.Deps) {
	h, a := handlers{d}, d.Access
	rt.API("accounts", "GET /api/accounts", a.User(h.list))
	rt.API("accounts", "POST /api/accounts", a.LedgerWrite(h.create))
	rt.API("accounts", "GET /api/accounts/{id}", a.User(h.get))
	rt.API("accounts", "PUT /api/accounts/{id}", a.LedgerWrite(h.update))
	rt.API("accounts", "PATCH /api/accounts/{id}", a.LedgerWrite(h.update))
	rt.API("accounts", "DELETE /api/accounts/{id}", a.LedgerWrite(h.remove))
	rt.API("accounts", "GET /api/accounts/{id}/cycles", a.User(h.cycles))
	rt.API("accounts", "GET /api/accounts/{id}/history", a.User(h.history))
	rt.API("accounts", "GET /api/accounts/{id}/repayment-cards", a.User(h.repaymentCards))
	rt.API("accounts", "POST /api/accounts/credit-card-repayment", a.LedgerWrite(h.repay))
	rt.API("accounts", "GET /api/credit-card-repayment-summaries/{id}", a.User(h.repaymentSummary))
	rt.API("accounts", "GET /api/repayment-plans", a.User(h.listPlans))
	rt.API("accounts", "POST /api/repayment-plans", a.LedgerWrite(h.createPlan))
	rt.API("accounts", "GET /api/repayment-plans/{id}", a.User(h.getPlan))
	rt.API("accounts", "PUT /api/repayment-plans/{id}", a.LedgerWrite(h.updatePlan))
	rt.API("accounts", "DELETE /api/repayment-plans/{id}", a.LedgerWrite(h.deletePlan))

	apitoken.BindLedger(rt, d, "GET /api/repayment-plans", h.listPlans, apitoken.PlanningRead)
	apitoken.BindLedger(rt, d, "POST /api/repayment-plans", h.createPlan, apitoken.PlanningWrite)
	apitoken.BindLedger(rt, d, "GET /api/repayment-plans/{id}", h.getPlan, apitoken.PlanningRead)
	apitoken.BindLedger(rt, d, "PUT /api/repayment-plans/{id}", h.updatePlan, apitoken.PlanningWrite)
	apitoken.BindLedger(rt, d, "DELETE /api/repayment-plans/{id}", h.deletePlan, apitoken.PlanningWrite)
	apitoken.BindLedger(rt, d, "GET /api/accounts/{id}", h.get, apitoken.ActivityRead, apitoken.AccountsRead)
	apitoken.BindLedger(rt, d, "GET /api/accounts/{id}/cycles", h.cycles, apitoken.ActivityRead, apitoken.AccountsRead)
	apitoken.BindLedger(rt, d, "GET /api/accounts/{id}/history", h.history, apitoken.ActivityRead, apitoken.AccountsRead)
	apitoken.BindLedger(rt, d, "GET /api/accounts/{id}/repayment-cards", h.repaymentCards, apitoken.ActivityRead, apitoken.AccountsRead)
	apitoken.BindLedger(rt, d, "POST /api/accounts/credit-card-repayment", h.repay, apitoken.ActivityWrite, apitoken.AccountsRead, apitoken.TransactionsWrite)
	apitoken.BindLedger(rt, d, "GET /api/credit-card-repayment-summaries/{id}", h.repaymentSummary, apitoken.ActivityRead, apitoken.AccountsRead)
}

func done() (*httpapi.Response, error) {
	return httpapi.JSON(http.StatusOK, map[string]bool{"ok": true})
}

// notFound 是讀取單一帳戶時的回應，文字和修改、刪除不同。
func notFound() error { return httpapi.Reject(http.StatusNotFound, "NotFound") }

func (h handlers) list(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ctx := r.Context()
	today, err := usertime.Today(h.d.Now(), id.Timezone)
	if err != nil {
		return nil, err
	}
	var out []map[string]any
	err = h.d.Store.ReadSnapshot(ctx, func(tx pgx.Tx) error {
		// 回應要包含資料表的每個欄位，所以不用 dbq 產生的型別。同一天建立的帳戶沒有固定順序，和 Node 相同。
		rows, err := tx.Query(ctx, "SELECT * FROM accounts WHERE user_id = $1 ORDER BY created_at", id.OwnerID)
		if err != nil {
			return err
		}
		if out, err = pgx.CollectRows(rows, store.RowMap); err != nil {
			return err
		}
		typed, err := typedAccounts(ctx, tx, id.OwnerID)
		if err != nil {
			return err
		}
		m, err := rates.Load(ctx, tx, id.OwnerID)
		if err != nil {
			return err
		}
		grouped, err := entriesByAccount(ctx, tx, id.OwnerID)
		if err != nil {
			return err
		}
		for _, row := range out {
			a := typed[row["id"].(string)]
			if err := decorate(ctx, tx, row, a, grouped[a.ID], m, today); err != nil {
				return err
			}
		}
		return nil
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, out)
}

func typedAccounts(ctx context.Context, db dbq.DBTX, ownerID string) (map[string]dbq.Account, error) {
	rows, err := dbq.New(db).AccountsList(ctx, ownerID)
	byID := make(map[string]dbq.Account, len(rows))
	for _, a := range rows {
		byID[a.ID] = a
	}
	return byID, err
}

func entriesByAccount(ctx context.Context, db dbq.DBTX, ownerID string) (map[string][]Entry, error) {
	rows, err := dbq.New(db).AccountsOwnerEntries(ctx, ownerID)
	grouped := map[string][]Entry{}
	for _, e := range rows {
		grouped[e.AccountID] = append(grouped[e.AccountID], Entry{e.Type, e.Amount, e.Currency, e.OriginalAmount})
	}
	return grouped, err
}

// decorate 在資料庫的原欄位之外加上計算結果，兩種名稱都要保留。
func decorate(ctx context.Context, db dbq.DBTX, row map[string]any, a dbq.Account, entries []Entry, m rates.Map, today string) error {
	currency := money.NormalizeCurrency(deref(a.Currency))
	balance, err := total(ctx, db, a.UserID, deref(a.InitialBalance), currency, entries, m)
	if err != nil {
		return err
	}
	rate, ok := m[currency]
	if !ok {
		if rate, err = rates.ToTWD(ctx, db, a.UserID, currency); err != nil {
			return err
		}
	}
	category := storedCategory(a.Category, a.AccountType)
	card, err := cardCycles(ctx, db, a, category, today, rate)
	if err != nil {
		return err
	}
	for k, v := range map[string]any{
		"icon": NormalizeIcon(deref(a.Icon)), "initialBalance": row["initial_balance"], "currency": currency,
		"balance": balance, "twdAccumulated": money.Round2(balance * rate),
		"linkedBankId": presence(a.LinkedBankID), "category": category, "overseasFeeRate": row["overseas_fee_rate"],
		"statementClosingDay": card.closingDay, "cycleSpending": card.spending,
		"cycleStart": card.current.start(), "cycleEnd": card.current.end(),
		"lastCycleStart": card.last.start(), "lastCycleEnd": card.last.end(),
		"lastCycleSpending": card.lastSpending, "lastCyclePayment": card.lastPayment,
		"excludeFromTotal": deref(a.ExcludeFromTotal) == 1, "isActive": a.IsActive == nil || *a.IsActive != 0,
		"updatedAt": deref(a.UpdatedAt),
	} {
		row[k] = v
	}
	return nil
}

func (c *Cycle) start() *string {
	if c == nil {
		return nil
	}
	return &c.Start
}

func (c *Cycle) end() *string {
	if c == nil {
		return nil
	}
	return &c.End
}

// cardSummary 是信用卡這一期和上一期的帳單。不是信用卡或沒有設定結帳日時都是 nil。
type cardSummary struct {
	closingDay                          *int64
	current, last                       *Cycle
	spending, lastSpending, lastPayment *float64
}

// cardCycles 的 rate 是卡片幣別的匯率，和計算餘額的相同。
func cardCycles(ctx context.Context, db dbq.DBTX, a dbq.Account, category, today string, rate float64) (cardSummary, error) {
	day := ClosingDay(a.StatementClosingDay)
	if category != CreditCard || day == nil {
		return cardSummary{}, nil
	}
	recent := StatementCycles(day, today, 2)
	if len(recent) < 2 {
		return cardSummary{closingDay: day}, nil
	}
	current, last := recent[0], recent[1]
	totals, err := spanTotals(ctx, db, a, rate, []span{
		{"expense", current}, {"expense", last},
		{"transfer_in", current}, // 上期帳單在這一期內繳款
	})
	if err != nil {
		return cardSummary{}, err
	}
	return cardSummary{day, &current, &last, &totals[0], &totals[1], &totals[2]}, nil
}

func (h handlers) create(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body, now := jsin.Read(r.Body, maxBody), h.d.Now()
	ref, ok := body.ClientRef()
	if !ok {
		return nil, invalid("clientRef", jsin.BadClientRef)
	}
	var out createdAccount
	err := h.d.Store.InTx(r.Context(), func(tx pgx.Tx) (err error) {
		if ref != "" {
			out, err = createOnce(r.Context(), tx, id.OwnerID, ref, body, now)
		} else {
			out.Account, err = Create(r.Context(), tx, id.OwnerID, body, now)
		}
		return err
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusCreated, out)
}

func (h handlers) get(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ctx := r.Context()
	var out any
	err := h.d.Store.ReadSnapshot(ctx, func(tx pgx.Tx) error {
		q := dbq.New(tx)
		a, err := owned(ctx, q, id.OwnerID, r.PathValue("id"), notFound)
		if err != nil {
			return err
		}
		entries, err := q.AccountsEntries(ctx, dbq.AccountsEntriesParams{AccountID: a.ID, UserID: id.OwnerID})
		if err != nil {
			return err
		}
		references, err := q.AccountsReferences(ctx, dbq.AccountsReferencesParams{ID: a.ID, UserID: id.OwnerID})
		if err != nil {
			return err
		}
		// 這裡不看交易幣別，有原幣金額就直接採用，和清單的 balance 不同。台幣取整數，外幣取兩位小數。
		balance := deref(a.InitialBalance)
		for _, e := range entries {
			balance += Delta(Entry(e), money.NormalizeCurrency(e.Currency), 1)
		}
		category := storedCategory(a.Category, a.AccountType)
		var day *int64
		if category == CreditCard {
			day = ClosingDay(a.StatementClosingDay)
		}
		out = accountDetail{
			ID: a.ID, Name: a.Name, Category: category, AccountType: a.AccountType, InitialBalance: a.InitialBalance,
			Currency: money.NormalizeCurrency(deref(a.Currency)), Icon: NormalizeIcon(deref(a.Icon)),
			ExcludeFromTotal: deref(a.ExcludeFromTotal) == 1, LinkedBankID: presence(a.LinkedBankID),
			OverseasFeeRate: a.OverseasFeeRate, StatementClosingDay: day, IsActive: a.IsActive == nil || *a.IsActive != 0,
			CurrentBalance: roundBalance(balance, money.NormalizeCurrency(deref(a.Currency))), ReferenceCount: references, UpdatedAt: deref(a.UpdatedAt),
		}
		return nil
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, out)
}

type accountDetail struct {
	ID                  string   `json:"id"`
	Name                string   `json:"name"`
	Category            string   `json:"category"`
	AccountType         *string  `json:"accountType"`
	InitialBalance      *float64 `json:"initialBalance"`
	Currency            string   `json:"currency"`
	Icon                string   `json:"icon"`
	ExcludeFromTotal    bool     `json:"excludeFromTotal"`
	LinkedBankID        *string  `json:"linkedBankId"`
	OverseasFeeRate     *float64 `json:"overseasFeeRate"`
	StatementClosingDay *int64   `json:"statementClosingDay"`
	IsActive            bool     `json:"isActive"`
	CurrentBalance      float64  `json:"currentBalance"`
	ReferenceCount      int64    `json:"referenceCount"`
	UpdatedAt           int64    `json:"updatedAt"`
}

func (h handlers) update(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body, now := jsin.Read(r.Body, maxBody), h.d.NowMS()
	var a Account
	err := h.d.Store.InTx(r.Context(), func(tx pgx.Tx) error {
		var err error
		a, err = Update(r.Context(), tx, id.OwnerID, r.PathValue("id"), body, now)
		return err
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, struct {
		OK        bool  `json:"ok"`
		UpdatedAt int64 `json:"updatedAt"`
	}{true, a.UpdatedAt})
}

func (h handlers) remove(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body := jsin.Read(r.Body, maxBody)
	expected := body["expectedUpdatedAt"]
	if expected == nil {
		expected = body["expected_updated_at"]
	}
	if query := r.URL.Query(); expected == nil && query.Has("expected_updated_at") {
		expected = query.Get("expected_updated_at")
	}
	err := h.d.Store.InTx(r.Context(), func(tx pgx.Tx) error {
		return Delete(r.Context(), tx, id.OwnerID, r.PathValue("id"), expected)
	})
	if err != nil {
		return nil, err
	}
	return done()
}

type cycleTotals struct {
	Cycle
	Current  bool    `json:"current"`
	Spending float64 `json:"spending"`
	Payment  float64 `json:"payment"`
}

func (h handlers) cycles(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ctx := r.Context()
	a, err := owned(ctx, dbq.New(h.d.Store.Pool), id.OwnerID, r.PathValue("id"), notFound)
	if err != nil {
		return nil, err
	}
	if storedCategory(a.Category, a.AccountType) != CreditCard {
		return nil, httpapi.RejectBody(http.StatusBadRequest, apiError{Error: "此帳戶不是信用卡", Code: "NotCreditCard"})
	}
	day := ClosingDay(a.StatementClosingDay)
	if day == nil {
		return nil, httpapi.RejectBody(http.StatusBadRequest, apiError{Error: "尚未設定結帳日", Code: "NoClosingDay"})
	}
	today, err := usertime.Today(h.d.Now(), id.Timezone)
	if err != nil {
		return nil, err
	}
	cycles := StatementCycles(day, today, cycleCount(r.URL.Query().Get("count")))
	var spans []span
	for _, c := range cycles {
		window, _ := PaymentWindow(day, c.End)
		spans = append(spans, span{"expense", c}, span{"transfer_in", window})
	}
	rate, err := rates.ToTWD(ctx, h.d.Store.Pool, id.OwnerID, deref(a.Currency))
	if err != nil {
		return nil, err
	}
	totals, err := spanTotals(ctx, h.d.Store.Pool, a, rate, spans)
	if err != nil {
		return nil, err
	}
	out := make([]cycleTotals, len(cycles))
	for i, c := range cycles {
		out[i] = cycleTotals{c, i == 0, totals[2*i], totals[2*i+1]}
	}
	return httpapi.JSON(http.StatusOK, struct {
		ID                  string        `json:"id"`
		Name                string        `json:"name"`
		Currency            string        `json:"currency"`
		StatementClosingDay int64         `json:"statementClosingDay"`
		Cycles              []cycleTotals `json:"cycles"`
	}{a.ID, a.Name, money.NormalizeCurrency(deref(a.Currency)), *day, out})
}

// cycleCount 對應 Math.max(1, Math.min(36, Number(count) || 12))，小數無條件捨去。
func cycleCount(raw string) int {
	n := jsin.Number(raw)
	if n == 0 || math.IsNaN(n) {
		n = 12
	}
	return int(max(1, min(36, n)))
}
