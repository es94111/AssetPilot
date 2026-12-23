package mcpserver

import (
	"context"
	"errors"
	"fmt"
	"math"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/accounts"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// repaymentTotal 分配用 64 位元整數計算，超過範圍的金額也當成無效。
func repaymentTotal(args arguments) (float64, error) {
	n := jsin.Number(args["totalAmount"])
	if !(n > 0 && n < math.MaxInt64) || n != math.Trunc(n) {
		return 0, refused("還款總金額須為大於 0 的整數")
	}
	return n, nil
}

// payingAccount 找出付款帳戶，並列出由它扣款、還有欠款的信用卡。
func payingAccount(ctx context.Context, db dbq.DBTX, ownerID, id string) (dbq.Account, string, error) {
	from, err := dbq.New(db).AccountsGet(ctx, dbq.AccountsGetParams{ID: id, UserID: ownerID})
	if errors.Is(err, pgx.ErrNoRows) {
		err = refused("付款帳戶不存在")
	}
	if err != nil {
		return from, "", err
	}
	if from.AccountType != nil && *from.AccountType == "信用卡" {
		return from, "", refused("付款帳戶不可為信用卡")
	}
	currency := ""
	if from.Currency != nil {
		currency = *from.Currency
	}
	return from, money.NormalizeCurrency(currency), nil
}

// allocate 依現在的欠款算出每張卡分配多少。試算和正式還款用同一份，結果才會一致。
func allocate(ctx context.Context, db dbq.DBTX, ownerID, fromID, currency string, total float64) ([]accounts.PayableCard, []accounts.AllocationDetail, error) {
	cards, err := accounts.CollectPayableCards(ctx, db, ownerID, fromID, currency)
	if err != nil {
		return nil, nil, err
	}
	if len(cards) == 0 {
		return nil, nil, refused("此付款帳戶目前沒有可還款的信用卡")
	}
	if total < float64(len(cards)) {
		return nil, nil, refused(fmt.Sprintf("金額過小，至少需 %d 才能讓每張卡都分配到", len(cards)))
	}
	details, err := accounts.ComputeRepayment(ctx, db, ownerID, currency, total, cards)
	return cards, details, err
}

type repaymentPreview struct {
	FromAccountID string                      `json:"fromAccountId"`
	Currency      string                      `json:"currency"`
	TotalAmount   float64                     `json:"totalAmount"`
	TotalDebt     float64                     `json:"totalDebt"`
	CardCount     int                         `json:"cardCount"`
	IsOverpay     bool                        `json:"isOverpay"`
	OverpayAmount float64                     `json:"overpayAmount"`
	Allocations   []accounts.PublicAllocation `json:"allocations"`
}

// previewRepayment 對應 get_credit_card_repayment_preview，在唯讀的交易裡計算，不可能寫入資料。
func (c *caller) previewRepayment(ctx context.Context, args arguments) (outcome, error) {
	scope, err := c.scope(ctx, args, false)
	if err != nil {
		return outcome{}, err
	}
	out := repaymentPreview{FromAccountID: args.text("fromAccountId"), Allocations: []accounts.PublicAllocation{}}
	if out.TotalAmount, err = repaymentTotal(args); err != nil {
		return outcome{}, err
	}
	err = c.read(ctx, func(q *queries) (err error) {
		if _, out.Currency, err = payingAccount(ctx, q.db, scope.OwnerID, out.FromAccountID); err != nil {
			return err
		}
		cards, details, err := allocate(ctx, q.db, scope.OwnerID, out.FromAccountID, out.Currency, out.TotalAmount)
		if err != nil {
			return err
		}
		for _, card := range cards {
			out.TotalDebt += card.Debt
		}
		for _, d := range details {
			out.Allocations = append(out.Allocations, d.Public())
		}
		out.CardCount = len(cards)
		return nil
	})
	if err != nil {
		return outcome{}, err
	}
	out.IsOverpay = out.TotalAmount > out.TotalDebt
	out.OverpayAmount = max(0, out.TotalAmount-out.TotalDebt)
	return queried("credit_card_repayment_preview", out), nil
}

type repaymentCreated struct {
	OK            bool                        `json:"ok"`
	SummaryID     string                      `json:"summaryId"`
	Date          string                      `json:"date"`
	FromAccountID string                      `json:"fromAccountId"`
	Currency      string                      `json:"currency"`
	TotalAmount   float64                     `json:"totalAmount"`
	Allocations   []accounts.PublicAllocation `json:"allocations"`
}

// repay 對應 create_credit_card_repayment。
//
// 欠款在上鎖之後才算，同時送出兩次全額還款時，第二次會看到已經還清。
func (c *caller) repay(ctx context.Context, args arguments) (outcome, error) {
	scope, err := c.scope(ctx, args, true)
	if err != nil {
		return outcome{}, err
	}
	total, invalid := repaymentTotal(args)
	key := args.text("idempotencyKey")
	if invalid != nil && key == "" {
		return outcome{}, invalid
	}
	data, id, replayed, err := c.once(ctx, scope, key, accounts.LockRepayment, func(tx pgx.Tx) (receipt, error) {
		if invalid != nil {
			return receipt{}, invalid
		}
		order := accounts.RepaymentOrder{
			OwnerID: scope.OwnerID, FromAccountID: args.text("fromAccountId"), Total: total, InputMode: accounts.InputTotal, AICreated: true,
		}
		from, currency, err := payingAccount(ctx, tx, order.OwnerID, order.FromAccountID)
		if err != nil {
			return receipt{}, err
		}
		order.FromAccountName, order.FromCurrency = from.Name, currency
		if order.Date, err = c.date(args, scope.Timezone); err != nil {
			return receipt{}, err
		}
		if !usertime.ValidDate(order.Date) { // Node 會存成空白，之後查不到這筆還款
			return receipt{}, refused("日期格式無效")
		}
		if _, order.Details, err = allocate(ctx, tx, order.OwnerID, order.FromAccountID, currency, total); err != nil {
			return receipt{}, err
		}
		result, err := accounts.ExecuteRepayment(ctx, tx, order, c.d.NowMS())
		return receipt{data: repaymentCreated{true, result.SummaryID, order.Date, order.FromAccountID, currency, total, result.Allocations}, id: result.SummaryID}, err
	})
	if err != nil || replayed {
		return outcome{data: data}, err
	}
	return outcome{data, &auditEntry{"mcp_create_credit_card_repayment", auditMetadata{
		RepaymentID: id, Summary: "信用卡還款 " + jsText(total) + " 元",
	}, scope}}, nil
}

type repaymentItem struct {
	ID          string                      `json:"id"`
	Date        string                      `json:"date"`
	From        repaymentPayer              `json:"fromAccount"`
	TotalAmount float64                     `json:"totalAmount"`
	InputMode   string                      `json:"inputMode"`
	CreatedAt   string                      `json:"createdAt"`
	Stale       bool                        `json:"stale"`
	Allocations []accounts.AllocationStatus `json:"allocations"`
}

// repaymentPayer 是還款當時的付款帳戶，帳戶後來改名也不變。
type repaymentPayer struct {
	ID       string `json:"id"`
	Name     string `json:"name"`
	Currency string `json:"currency"`
}

func (c *caller) listRepayments(ctx context.Context, args arguments) (outcome, error) {
	scope, err := c.scope(ctx, args, false)
	if err != nil {
		return outcome{}, err
	}
	p, err := paginate(args)
	if err != nil {
		return outcome{}, err
	}
	from, to := args.text("dateFrom"), args.text("dateTo")
	var out listing[repaymentItem]
	err = c.read(ctx, func(q *queries) error {
		total, err := q.MCPCountRepayments(ctx, dbq.MCPCountRepaymentsParams{UserID: scope.OwnerID, DateFrom: from, DateTo: to})
		if err != nil {
			return err
		}
		rows, err := q.MCPRepayments(ctx, dbq.MCPRepaymentsParams{UserID: scope.OwnerID, DateFrom: from, DateTo: to, PageSize: p.limit(), Skip: p.skip()})
		if err != nil {
			return err
		}
		items := make([]repaymentItem, len(rows))
		for i, row := range rows {
			cards, stale, err := accounts.EvaluateRepayment(ctx, q.db, scope.OwnerID, row.Date, row.FromAccountID, row.Allocations)
			if err != nil {
				return err
			}
			items[i] = repaymentItem{
				row.ID, row.Date, repaymentPayer{row.FromAccountID, row.FromAccountName, row.FromCurrency},
				row.TotalAmount, row.InputMode, usertime.ISOMillis(row.CreatedAt), stale, cards,
			}
		}
		out = paged(p, total, items)
		return nil
	})
	return queried("credit_card_repayments_list", out), err
}
