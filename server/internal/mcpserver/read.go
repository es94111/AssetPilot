package mcpserver

import (
	"context"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/budgets"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/recurring"
	"github.com/es94111/AssetPilot/server/internal/reports"
)

// queries 是一次查詢用的資料庫連線。
type queries struct {
	*dbq.Queries
	db dbq.DBTX
}

func newQueries(tx pgx.Tx) *queries {
	return &queries{dbq.New(reports.NodePlan(tx)), tx}
}

type ledgerItem struct {
	LedgerID string `json:"ledgerId"`
	Name     string `json:"name"`
	Role     string `json:"role"`
	Shared   bool   `json:"isShared"`
	ReadOnly bool   `json:"readOnly"`
}

func (c *caller) listLedgers(ctx context.Context, _ arguments) (outcome, error) {
	ledgers, err := c.d.Ledger.ListAuthorized(ctx, c.who.UserID)
	if err != nil {
		return outcome{}, err
	}
	items := make([]ledgerItem, len(ledgers))
	for i, l := range ledgers {
		items[i] = ledgerItem{l.LedgerID, l.Name, string(l.Role), l.Shared, l.Role == auth.RoleViewer}
	}
	return queried("ledgers_list", map[string][]ledgerItem{"items": items}), nil
}

// transactionItem 對應 mapTransactionRowForMcp，更新備註的結果也用這個格式。
type transactionItem struct {
	ID           string  `json:"id"`
	Type         string  `json:"type"`
	Amount       float64 `json:"amount"`
	Currency     string  `json:"currency"`
	Date         string  `json:"date"`
	CategoryID   *string `json:"categoryId"`
	CategoryName *string `json:"categoryName"`
	AccountID    *string `json:"accountId"`
	AccountName  *string `json:"accountName"`
	Note         string  `json:"note"`
}

func viewTransaction(t dbq.MCPTransactionRow) transactionItem {
	return transactionItem{
		t.ID, t.Type, t.Amount, t.Currency, t.Date, orNull(t.CategoryID), orNull(t.CategoryName), orNull(t.AccountID), orNull(t.AccountName), t.Note,
	}
}

func (c *caller) listTransactions(ctx context.Context, args arguments) (outcome, error) {
	p, err := paginate(args) // 只有這個工具先檢查分頁再檢查帳本
	if err != nil {
		return outcome{}, err
	}
	scope, err := c.scope(ctx, args, false)
	if err != nil {
		return outcome{}, err
	}
	exclude, _ := args["excludeTransfer"].(bool)
	filter := dbq.MCPCountTransactionsParams{
		UserID: scope.OwnerID, DateFrom: args.text("dateFrom"), DateTo: args.text("dateTo"), Type: args.text("type"), ExcludeTransfer: exclude,
		CategoryID: args.text("categoryId"), AccountID: args.text("accountId"), Keyword: args.text("keyword"),
	}
	var out listing[transactionItem]
	err = c.read(ctx, func(q *queries) error {
		total, err := q.MCPCountTransactions(ctx, filter)
		if err != nil {
			return err
		}
		rows, err := q.MCPTransactions(ctx, dbq.MCPTransactionsParams{
			UserID: filter.UserID, DateFrom: filter.DateFrom, DateTo: filter.DateTo, Type: filter.Type, ExcludeTransfer: filter.ExcludeTransfer,
			CategoryID: filter.CategoryID, AccountID: filter.AccountID, Keyword: filter.Keyword, PageSize: p.limit(), Skip: p.skip(),
		})
		if err != nil {
			return err
		}
		items := make([]transactionItem, len(rows))
		for i, row := range rows {
			items[i] = viewTransaction(dbq.MCPTransactionRow(row))
		}
		out = paged(p, total, items)
		return nil
	})
	return queried("transactions_list", out), err
}

func (c *caller) summarize(ctx context.Context, args arguments) (outcome, error) {
	scope, err := c.scope(ctx, args, false)
	if err != nil {
		return outcome{}, err
	}
	var out reports.Summary
	err = c.read(ctx, func(q *queries) (err error) {
		// 沒有指定時區時採用資料擁有者的設定，和 Node 相同。
		options := reports.SummaryOptions{Type: args.text("type"), From: args.text("from"), To: args.text("to")}
		out, err = reports.LoadSummary(ctx, q.db, c.d.Now(), scope.OwnerID, options, "")
		return err
	})
	return queried("reports_summary", out), err
}

// listOwned 是只依帳本與分頁查詢的清單。
func listOwned[Row, Item any](
	c *caller, ctx context.Context, args arguments, scopeName string,
	count func(q *queries, ownerID string) (int64, error),
	rows func(q *queries, ownerID string, p page) ([]Row, error), view func(Row) Item,
) (outcome, error) {
	scope, err := c.scope(ctx, args, false)
	if err != nil {
		return outcome{}, err
	}
	p, err := paginate(args)
	if err != nil {
		return outcome{}, err
	}
	var out listing[Item]
	err = c.read(ctx, func(q *queries) error {
		total, err := count(q, scope.OwnerID)
		if err != nil {
			return err
		}
		found, err := rows(q, scope.OwnerID, p)
		if err != nil {
			return err
		}
		items := make([]Item, len(found))
		for i, row := range found {
			items[i] = view(row)
		}
		out = paged(p, total, items)
		return nil
	})
	return queried(scopeName, out), err
}

type accountItem struct {
	ID               string  `json:"id"`
	Name             string  `json:"name"`
	Category         *string `json:"category"`
	AccountType      *string `json:"accountType"`
	Currency         string  `json:"currency"`
	InitialBalance   float64 `json:"initialBalance"`
	ExcludeFromTotal bool    `json:"excludeFromTotal"`
}

func (c *caller) listAccounts(ctx context.Context, args arguments) (outcome, error) {
	return listOwned(c, ctx, args, "accounts_list",
		func(q *queries, owner string) (int64, error) { return q.MCPCountAccounts(ctx, owner) },
		func(q *queries, owner string, p page) ([]dbq.MCPAccountsRow, error) {
			return q.MCPAccounts(ctx, dbq.MCPAccountsParams{UserID: owner, PageSize: p.limit(), Skip: p.skip()})
		},
		func(a dbq.MCPAccountsRow) accountItem {
			return accountItem{a.ID, a.Name, orNull(a.Category), orNull(a.AccountType), a.Currency, a.InitialBalance, a.ExcludeFromTotal}
		})
}

type categoryItem struct {
	ID       string  `json:"id"`
	Name     string  `json:"name"`
	Type     string  `json:"type"`
	Color    *string `json:"color"`
	ParentID *string `json:"parentId"`
}

func (c *caller) listCategories(ctx context.Context, args arguments) (outcome, error) {
	return listOwned(c, ctx, args, "categories_list",
		func(q *queries, owner string) (int64, error) { return q.MCPCountCategories(ctx, owner) },
		func(q *queries, owner string, p page) ([]dbq.MCPCategoriesRow, error) {
			return q.MCPCategories(ctx, dbq.MCPCategoriesParams{UserID: owner, PageSize: p.limit(), Skip: p.skip()})
		},
		func(r dbq.MCPCategoriesRow) categoryItem {
			return categoryItem{r.ID, r.Name, r.Type, r.Color, orNull(r.ParentID)}
		})
}

type budgetItem struct {
	ID         string  `json:"id"`
	CategoryID *string `json:"categoryId"`
	YearMonth  *string `json:"yearMonth"`
	Amount     float64 `json:"amount"`
	Used       float64 `json:"used"`
}

func (c *caller) listBudgets(ctx context.Context, args arguments) (outcome, error) {
	month := args.text("yearMonth")
	return listOwned(c, ctx, args, "budgets_list",
		func(q *queries, owner string) (int64, error) {
			return q.MCPCountBudgets(ctx, dbq.MCPCountBudgetsParams{UserID: owner, YearMonth: month})
		},
		func(q *queries, owner string, p page) ([]budgets.Budget, error) {
			rows, err := q.MCPBudgets(ctx, dbq.MCPBudgetsParams{UserID: owner, YearMonth: month, PageSize: p.limit(), Skip: p.skip()})
			if err != nil {
				return nil, err
			}
			list := make([]budgets.Budget, len(rows))
			for i, r := range rows {
				list[i] = budgets.Budget{ID: r.ID, CategoryID: r.CategoryID, YearMonth: r.YearMonth, Amount: r.Amount}
			}
			return list, budgets.FillUsed(ctx, q.db, owner, list)
		},
		func(b budgets.Budget) budgetItem {
			category := ""
			if b.CategoryID != nil {
				category = *b.CategoryID
			}
			return budgetItem{b.ID, orNull(category), b.YearMonth, b.Amount, b.Used}
		})
}

type recurringItem struct {
	ID         string  `json:"id"`
	Type       string  `json:"type"`
	Amount     float64 `json:"amount"`
	Currency   string  `json:"currency"`
	CategoryID *string `json:"categoryId"`
	AccountID  *string `json:"accountId"`
	Frequency  string  `json:"frequency"`
	StartDate  *string `json:"startDate"`
	Note       string  `json:"note"`
	IsActive   bool    `json:"isActive"`
}

func (c *caller) listRecurring(ctx context.Context, args arguments) (outcome, error) {
	return listOwned(c, ctx, args, "recurring_list",
		func(q *queries, owner string) (int64, error) { return q.MCPCountRecurring(ctx, owner) },
		func(q *queries, owner string, p page) ([]dbq.MCPRecurringRow, error) {
			return q.MCPRecurring(ctx, dbq.MCPRecurringParams{UserID: owner, PageSize: p.limit(), Skip: p.skip()})
		},
		func(r dbq.MCPRecurringRow) recurringItem {
			return recurringItem{r.ID, r.Type, recurring.InTWD(r.Amount, &r.Currency), r.Currency, orNull(r.CategoryID), orNull(r.AccountID), r.Frequency, r.StartDate, r.Note, r.IsActive}
		})
}
