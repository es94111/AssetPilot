package mcpserver

import (
	"cmp"
	"context"
	"errors"
	"math"

	"github.com/cockroachdb/apd/v3"
	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/accounts"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/ledger"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/rates"
	"github.com/es94111/AssetPilot/server/internal/textx"
	"github.com/es94111/AssetPilot/server/internal/transactions"
	"github.com/es94111/AssetPilot/server/internal/usertime"
	"github.com/es94111/AssetPilot/server/internal/webhooks"
)

const errAccount = refused("帳戶不存在或無權限")

// createdTransaction 是新增收入或支出的結果。金額是原幣。
type createdTransaction struct {
	ID         string  `json:"id"`
	Type       string  `json:"type"`
	Amount     float64 `json:"amount"`
	Currency   string  `json:"currency"`
	Date       string  `json:"date"`
	CategoryID *string `json:"categoryId"`
	AccountID  string  `json:"accountId"`
	Note       string  `json:"note"`
	CreatedAt  string  `json:"createdAt"`
}

// entry 是檢查過的新增內容。
type entry struct {
	kind   string
	amount float64
	date   string
}

// createTransaction 對應 create_transaction。
//
// 收入與支出會送出 transaction.created，和網頁、公開 API 相同。Node 不會送，串接的程式會漏掉 AI 記的帳。
func (c *caller) createTransaction(ctx context.Context, args arguments) (outcome, error) {
	scope, err := c.scope(ctx, args, true)
	if err != nil {
		return outcome{}, err
	}
	e, invalid := c.parseEntry(args, scope.Timezone)
	key := args.text("idempotencyKey")
	if invalid != nil && key == "" {
		return outcome{}, invalid
	}
	var summary string
	data, id, replayed, err := c.once(ctx, scope, key, transactions.Lock, func(tx pgx.Tx) (receipt, error) {
		// 冪等鍵先於內容檢查：重送時內容寫錯也會拿到第一次的結果。
		if invalid != nil {
			return receipt{}, invalid
		}
		if e.kind == "transfer" {
			r, err := c.transfer(ctx, tx, scope, e, args)
			summary = "轉帳 " + jsText(e.amount) + " 元"
			return r, err
		}
		r, err := c.incomeOrExpense(ctx, tx, scope, e, args)
		summary = map[string]string{"income": "收入", "expense": "支出"}[e.kind] + " " + jsText(e.amount) + " 元"
		return r, err
	})
	if err != nil || replayed { // 重送沒有新增資料，不再寫稽核
		return outcome{data: data}, err
	}
	return outcome{data, &auditEntry{"mcp_create_transaction", auditMetadata{TransactionID: id, Summary: summary}, scope}}, nil
}

// parseEntry 依 Node 的順序檢查類型、金額、日期。
func (c *caller) parseEntry(args arguments, timezone string) (entry, error) {
	e := entry{kind: args.text("type"), amount: math.NaN()}
	if e.kind != "income" && e.kind != "expense" && e.kind != "transfer" {
		return e, refused("交易類型無效")
	}
	if raw, ok := args["amount"]; ok {
		e.amount = jsin.Number(raw)
	}
	if !(e.amount > 0) || math.IsInf(e.amount, 0) {
		return e, refused("金額必須大於 0")
	}
	var err error
	if e.date, err = c.date(args, timezone); err != nil {
		return e, err
	}
	if !usertime.ValidDate(e.date) {
		return e, refused("日期格式無效")
	}
	return e, nil
}

// date 沒有填日期時是帳本時區的今天，看不懂時是空字串。
func (c *caller) date(args arguments, timezone string) (string, error) {
	if textx.Trim(args.text("date")) == "" {
		return usertime.Today(c.d.Now(), timezone)
	}
	return usertime.NormalizeDate(args.text("date")), nil
}

func (c *caller) transfer(ctx context.Context, tx pgx.Tx, scope ledger.Scope, e entry, args arguments) (receipt, error) {
	from, to := args.text("fromAccountId"), args.text("toAccountId")
	if from == "" || to == "" {
		return receipt{}, refused("缺少帳戶資訊")
	}
	if from == to {
		return receipt{}, refused("轉出與轉入帳戶不可相同")
	}
	currencies := make([]string, 2)
	for i, id := range []string{from, to} {
		account, err := findAccount(ctx, tx, scope.OwnerID, id)
		if err != nil {
			return receipt{}, err
		}
		currencies[i] = money.NormalizeCurrency(account.Currency)
	}
	if currencies[0] != currencies[1] {
		return receipt{}, refused("CrossCurrencyTransfer：跨幣別請分開記一筆支出＋一筆收入")
	}
	converted, err := rates.Convert(ctx, tx, scope.OwnerID, e.amount, currencies[0], "")
	if err != nil {
		return receipt{}, err
	}
	pair, err := transactions.InsertTransferPair(ctx, tx, c.d.NowMS(), transactions.TransferInput{
		OwnerID: scope.OwnerID, FromAccountID: from, ToAccountID: to, FromCurrency: currencies[0], ToCurrency: currencies[1],
		TWD: converted.TWD, OriginalAmount: converted.OriginalAmount, FXRate: converted.FxRate, Date: e.date,
		Note: cmp.Or(args.text("note"), "轉帳"), AICreated: true,
	})
	return receipt{data: pair, id: pair.Out.ID, linkedID: pair.In.ID}, err
}

func findAccount(ctx context.Context, tx pgx.Tx, ownerID, id string) (dbq.TransactionsAccountRow, error) {
	account, err := dbq.New(tx).TransactionsAccount(ctx, dbq.TransactionsAccountParams{ID: id, UserID: ownerID})
	if errors.Is(err, pgx.ErrNoRows) {
		err = errAccount
	}
	return account, err
}

func (c *caller) incomeOrExpense(ctx context.Context, tx pgx.Tx, scope ledger.Scope, e entry, args arguments) (receipt, error) {
	in := transactions.IncomeExpenseInput{
		OwnerID: scope.OwnerID, Type: e.kind, Date: e.date, AccountID: args.text("accountId"), CategoryID: args.text("categoryId"),
		Note: args.text("note"), AICreated: true,
	}
	q := dbq.New(tx)
	if in.AccountID == "" {
		owned, err := q.MCPAccountIDs(ctx, scope.OwnerID)
		switch {
		case err != nil:
			return receipt{}, err
		case len(owned) == 0:
			return receipt{}, errAccount
		case len(owned) > 1:
			return receipt{}, refused("使用者名下有多個帳戶，請指定 accountId")
		}
		in.AccountID = owned[0]
	}
	account, err := findAccount(ctx, tx, scope.OwnerID, in.AccountID)
	if err != nil {
		return receipt{}, err
	}
	if e.kind == "expense" && account.IsCard && account.Disabled {
		return receipt{}, refused(transactions.ErrCardDisabled.Error())
	}
	if in.CategoryID != "" {
		category, err := q.TransactionsCategory(ctx, dbq.TransactionsCategoryParams{ID: in.CategoryID, UserID: scope.OwnerID})
		switch {
		case errors.Is(err, pgx.ErrNoRows): // 找不到的分類視為未分類，不拒絕
			in.CategoryID = ""
		case err != nil:
			return receipt{}, err
		case category.ParentID == "": // 網頁與公開 API 都不接受，之後在網頁編輯會存不了
			return receipt{}, refused("交易必須指派至子分類，不能直接掛在父分類底下")
		}
	}
	if err := price(ctx, tx, &in, e.amount, args); err != nil {
		return receipt{}, err
	}
	created, err := transactions.InsertIncomeExpense(ctx, tx, c.d.NowMS(), in)
	if err != nil {
		return receipt{}, err
	}
	queued, err := webhooks.EmitTransactionEvent(ctx, tx, in.OwnerID, webhooks.TransactionCreated, webhooks.TransactionEventRow{
		ID: created.ID, Type: in.Type, Amount: in.TWD, Currency: &in.Currency, Date: in.Date,
		AccountID: &in.AccountID, CategoryID: orNull(in.CategoryID), Note: in.Note,
	}, c.d.NowMS())
	return receipt{data: createdTransaction{
		created.ID, e.kind, in.OriginalAmount, in.Currency, e.date, orNull(in.CategoryID), in.AccountID, in.Note, usertime.ISOMillis(created.UpdatedAt),
	}, id: created.ID, queued: queued}, err
}

// price 換算台幣金額並計算國外刷卡手續費。
func price(ctx context.Context, tx pgx.Tx, in *transactions.IncomeExpenseInput, original float64, args arguments) error {
	rate := ""
	if v, ok := args["fxRate"]; ok {
		rate = jsin.Text(v)
	}
	converted, err := rates.Convert(ctx, tx, in.OwnerID, original, cmp.Or(args.text("currency"), "TWD"), rate)
	if err != nil {
		return err
	}
	in.FXFee, err = accounts.OverseasFee(ctx, tx, in.OwnerID, accounts.FeeInput{
		AccountID: in.AccountID, Currency: converted.Currency, TWDBase: converted.TWD,
	})
	if err != nil {
		return err
	}
	amount, err := new(apd.Decimal).SetFloat64(money.Round2(converted.OriginalAmount))
	if err != nil {
		return err
	}
	fx, err := money.ParseDecimal(converted.FxRate)
	if err != nil {
		return err
	}
	total, err := money.ToTWD(amount, fx, new(apd.Decimal))
	if err != nil {
		return err
	}
	in.Currency, in.OriginalAmount, in.FXRate = converted.Currency, converted.OriginalAmount, converted.FxRate
	in.TWD, err = total.Float64()
	return err
}

// updateNote 對應 update_transaction_note。只改備註，舊的備註留著讓使用者可以還原。
func (c *caller) updateNote(ctx context.Context, args arguments) (outcome, error) {
	scope, err := c.scope(ctx, args, true)
	if err != nil {
		return outcome{}, err
	}
	id, note := args.text("transactionId"), args.text("note")
	if textx.Len(note) > 200 { // TRANSACTION_NOTE_MAX_LENGTH
		return outcome{}, refused("備註長度不可超過 200 字")
	}
	var updated dbq.MCPTransactionRow
	queued := 0
	err = c.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		if err := transactions.Lock(ctx, tx, scope.OwnerID); err != nil {
			return err
		}
		q := dbq.New(tx)
		fee, err := q.MCPNoteTarget(ctx, dbq.MCPNoteTargetParams{ID: id, UserID: scope.OwnerID})
		if errors.Is(err, pgx.ErrNoRows) {
			return refused("交易不存在或無權限")
		}
		if err != nil {
			return err
		}
		if block := transactions.FindEditBlock(fee); block != nil {
			return refused(block.Message)
		}
		if err := q.MCPUpdateNote(ctx, dbq.MCPUpdateNoteParams{Note: note, NowMs: c.d.NowMS(), ID: id, UserID: scope.OwnerID}); err != nil {
			return err
		}
		updated, err = q.MCPTransaction(ctx, dbq.MCPTransactionParams{ID: id, UserID: scope.OwnerID})
		if err != nil {
			return err
		}
		queued, err = webhooks.EmitTransactionEvent(ctx, tx, scope.OwnerID, webhooks.TransactionUpdated, webhooks.TransactionEventRow{
			ID: updated.ID, Type: updated.Type, Amount: updated.Amount, Currency: &updated.Currency, Date: updated.Date,
			AccountID: orNull(updated.AccountID), CategoryID: orNull(updated.CategoryID), Note: updated.Note,
		}, c.d.NowMS())
		return err
	})
	if err != nil {
		return outcome{}, err
	}
	if queued > 0 {
		webhooks.From(c.d).TriggerDelivery()
	}
	return outcome{struct {
		OK          bool            `json:"ok"`
		Transaction transactionItem `json:"transaction"`
	}{true, viewTransaction(updated)}, &auditEntry{"mcp_update_transaction_note", auditMetadata{TransactionID: id}, scope}}, nil
}
