package apiv1

import (
	"errors"
	"net/http"
	"regexp"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/accounts"
	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/budgets"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/ledger"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/rates"
	"github.com/es94111/AssetPilot/server/internal/recurring"
	"github.com/es94111/AssetPilot/server/internal/reports"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// account 是帳戶清單的一筆。新增與修改回傳的是 accounts.Account，沒有餘額但有 updatedAt。
type account struct {
	ID                  string   `json:"id"`
	Name                string   `json:"name"`
	Category            string   `json:"category"`
	AccountType         string   `json:"accountType"`
	Currency            string   `json:"currency"`
	InitialBalance      float64  `json:"initialBalance"`
	Balance             float64  `json:"balance"`
	TWDBalance          float64  `json:"twdBalance"`
	Icon                string   `json:"icon"`
	IsActive            bool     `json:"isActive"`
	ExcludeFromTotal    bool     `json:"excludeFromTotal"`
	LinkedBankID        *string  `json:"linkedBankId"`
	OverseasFeeRate     *float64 `json:"overseasFeeRate"`
	StatementClosingDay *int64   `json:"statementClosingDay"`
}

func newAccount(r dbq.APIV1AccountsRow) account {
	a := account{
		ID: r.ID, Name: r.Name, Category: deref(r.Category), AccountType: "null", // 對應 String(null)
		Currency: money.NormalizeCurrency(deref(r.Currency)), InitialBalance: deref(finite(r.InitialBalance)),
		Icon: accounts.NormalizeIcon(deref(r.Icon)),
		// NULL 在這裡是停用，站內 API 則當成啟用。
		IsActive: deref(r.IsActive) != 0, ExcludeFromTotal: deref(r.ExcludeFromTotal) == 1,
		LinkedBankID: presence(r.LinkedBankID), OverseasFeeRate: finite(r.OverseasFeeRate),
	}
	if r.AccountType != nil {
		a.AccountType = *r.AccountType
	}
	if a.Category == "" {
		a.Category = accounts.CategoryFromType(deref(r.AccountType))
	}
	if a.Category == accounts.CreditCard {
		a.StatementClosingDay = accounts.ClosingDay(r.StatementClosingDay)
	}
	return a
}

func (h handlers) accounts(r *http.Request, _ apitoken.Token, scope ledger.Scope) (*httpapi.Response, error) {
	ctx, out := r.Context(), []account{}
	err := h.d.Store.ReadSnapshot(ctx, func(tx pgx.Tx) error {
		rows, err := dbq.New(tx).APIV1Accounts(ctx, scope.OwnerID)
		if err != nil {
			return err
		}
		m, err := rates.Load(ctx, tx, scope.OwnerID)
		if err != nil {
			return err
		}
		out = make([]account, len(rows))
		for i, row := range rows {
			a := newAccount(row)
			if a.Balance, err = accounts.Balance(ctx, tx, scope.OwnerID, a.ID, a.InitialBalance, a.Currency, m); err != nil {
				return err
			}
			rate, known := m[a.Currency]
			if !known {
				if rate, err = rates.ToTWD(ctx, tx, scope.OwnerID, a.Currency); err != nil {
					return err
				}
			}
			a.TWDBalance = money.Round2(a.Balance * rate)
			out[i] = a
		}
		return nil
	})
	if err != nil {
		return nil, err
	}
	return ok(map[string][]account{"accounts": out})
}

type accountBody struct {
	Account accounts.Account `json:"account"`
}

// createAccount 只從標頭或網址選帳本，而且在讀本文之前，和其他寫入的路由不同。本文的 ledgerId 沒有作用。
func (h handlers) createAccount(r *http.Request, _ apitoken.Token, scope ledger.Scope) (*httpapi.Response, error) {
	body, err := apitoken.ReadBody(r)
	if err != nil {
		return nil, err
	}
	var out accountBody
	err = h.inTx(r.Context(), func(tx pgx.Tx) (err error) {
		out.Account, err = accounts.Create(r.Context(), tx, scope.OwnerID, body, h.d.Now())
		return err
	})
	if err != nil {
		return nil, err
	}
	return apitoken.JSON(http.StatusCreated, out)
}

func (h handlers) updateAccount(r *http.Request, scope ledger.Scope, body jsin.Body) (*httpapi.Response, error) {
	var out accountBody
	err := h.inTx(r.Context(), func(tx pgx.Tx) (err error) {
		out.Account, err = accounts.Update(r.Context(), tx, scope.OwnerID, r.PathValue("id"), body, h.d.NowMS())
		return err
	})
	if err != nil {
		return nil, err
	}
	return ok(out)
}

func (h handlers) deleteAccount(r *http.Request, scope ledger.Scope, body jsin.Body) (*httpapi.Response, error) {
	expected := body["expectedUpdatedAt"]
	if expected == nil {
		expected = body["expected_updated_at"]
	}
	if values := apitoken.QueryValues(r, "expected_updated_at"); expected == nil && len(values) > 0 {
		expected = values[0]
	}
	err := h.inTx(r.Context(), func(tx pgx.Tx) error {
		return accounts.Delete(r.Context(), tx, scope.OwnerID, r.PathValue("id"), expected)
	})
	if err != nil {
		return nil, err
	}
	return ok(map[string]bool{"ok": true})
}

type ledgerItem struct {
	ID          string `json:"id"`
	Name        string `json:"name"`
	IsShared    bool   `json:"isShared"`
	IsPersonal  bool   `json:"isPersonal"`
	Role        string `json:"role"`
	MemberCount int64  `json:"memberCount"`
	CreatedAt   int64  `json:"createdAt"`
}

// ledgers 列出權杖所屬使用者的帳本，用來查 ledgerId，不受這次選的帳本影響。
func (h handlers) ledgers(r *http.Request, token apitoken.Token) (*httpapi.Response, error) {
	if _, err := h.d.Ledger.EnsurePersonal(r.Context(), token.UserID); err != nil {
		return nil, err
	}
	rows, err := dbq.New(h.d.Store.Pool).LedgerList(r.Context(), token.UserID)
	if err != nil {
		return nil, err
	}
	out := make([]ledgerItem, len(rows))
	for i, row := range rows {
		shared := row.IsShared == 1
		out[i] = ledgerItem{row.ID, row.Name, shared, !shared, row.Role, row.MemberCount, row.CreatedAt}
	}
	return ok(map[string][]ledgerItem{"ledgers": out})
}

var yearMonth = regexp.MustCompile(`^\d{4}-(0[1-9]|1[0-2])$`)

func (h handlers) budgets(r *http.Request, _ apitoken.Token, scope ledger.Scope) (*httpapi.Response, error) {
	month := query(r, "yearMonth")
	if month != "" && !yearMonth.MatchString(month) {
		return nil, invalid("yearMonth", "月份格式無效（需為 YYYY-MM）")
	}
	list, err := budgets.List(r.Context(), h.d.Store.Pool, scope.OwnerID, month)
	if err != nil {
		return nil, err
	}
	return ok(map[string][]budgets.Budget{"budgets": list})
}

func (h handlers) recurring(r *http.Request, _ apitoken.Token, scope ledger.Scope) (*httpapi.Response, error) {
	list, err := recurring.List(r.Context(), h.d.Store.Pool, scope.OwnerID)
	if err != nil {
		return nil, err
	}
	return ok(map[string][]recurring.Summary{"recurring": list})
}

type statsSide struct {
	Total             float64                `json:"total"`
	CategoryBreakdown []reports.CategoryNode `json:"categoryBreakdown"`
}

type statsBody struct {
	PeriodStart string    `json:"periodStart"`
	PeriodEnd   string    `json:"periodEnd"`
	Income      statsSide `json:"income"`
	Expense     statsSide `json:"expense"`
	NetTotal    float64   `json:"netTotal"`
}

func (h handlers) stats(r *http.Request, _ apitoken.Token, scope ledger.Scope) (*httpapi.Response, error) {
	from, to := query(r, "from"), query(r, "to")
	for _, p := range [][2]string{{"from", from}, {"to", to}} {
		if p[1] != "" && !usertime.ValidDate(p[1]) {
			return nil, invalid(p[0], "日期格式無效（需為 YYYY-MM-DD）")
		}
	}
	// 個人帳本的時區欄位只是預設值，留空才會改用使用者自己的時區。
	timezone := ""
	if scope.Shared {
		timezone = scope.Timezone
	}
	var sums reports.IncomeExpense
	err := h.d.Store.ReadSnapshot(r.Context(), func(tx pgx.Tx) (err error) {
		sums, err = reports.LoadIncomeExpense(r.Context(), tx, h.d.Now(), scope.OwnerID, from, to, timezone)
		return err
	})
	if errors.Is(err, reports.ErrInvalidDateRange) {
		return nil, invalid("from", reports.ErrInvalidDateRange.Error())
	}
	if err != nil {
		return nil, err
	}
	return ok(statsBody{
		sums.Expense.PeriodStart, sums.Expense.PeriodEnd, statsSide{sums.Income.Total, sums.Income.CategoryBreakdown},
		statsSide{sums.Expense.Total, sums.Expense.CategoryBreakdown}, sums.NetTotal,
	})
}
