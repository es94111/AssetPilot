package transactions

import (
	"cmp"
	"context"
	"errors"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/invoices"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/store"
)

// Lock 依固定順序拿帳戶、分類、交易三把擁有者鎖。寫入交易前先呼叫，之後才讀資料。
// 同時需要 recurring 鎖的呼叫端請自己依共用說明的順序逐一上鎖。
func Lock(ctx context.Context, tx pgx.Tx, ownerID string) error {
	for _, domain := range []string{"accounts", "categories", "transactions"} {
		if err := store.LockOwner(ctx, tx, domain, ownerID); err != nil {
			return err
		}
	}
	return nil
}

// FeeInput 對應 FeeTransactionInput。空字串代表沒有。
type FeeInput struct {
	OwnerID          string
	MainID           string  // 對應的原交易
	Amount           float64 // 台幣，寫入前會取整數，負數當成 0
	Date             string
	CategoryID       string
	AccountID        string
	ExcludeFromStats bool
	Note             string // 空字串時用 FXFeeNote
	RecurringID      string
	ScheduledDate    string // 空字串寫成 NULL
	AICreated        bool
}

// InsertFee 對應 insertFeeTransaction，回傳手續費交易的 ID。只新增手續費這一筆，
// 原交易的 linked_id 要由呼叫端更新。
func InsertFee(ctx context.Context, tx pgx.Tx, nowMS int64, in FeeInput) (string, error) {
	id := ids.New()
	amount := max(0, money.JSRound(in.Amount))
	return id, dbq.New(tx).TransactionsInsert(ctx, dbq.TransactionsInsertParams{
		ID: id, UserID: in.OwnerID, Type: "expense", TwdAmount: amount, Currency: "TWD", OriginalAmount: amount,
		FxRate: "1", Date: in.Date, CategoryID: optional(in.CategoryID), AccountID: optional(in.AccountID),
		Note: cmp.Or(in.Note, FXFeeNote), ExcludeFromStats: flag(in.ExcludeFromStats), LinkedID: in.MainID,
		IsFxFee: 1, SourceRecurringID: in.RecurringID, ScheduledDate: optional(in.ScheduledDate),
		AiCreated: flag(in.AICreated), NowMs: nowMS,
	})
}

// DisabledCreditCard 對應 isDisabledCreditCard。accountID 是空字串或不存在時回傳 false。
func DisabledCreditCard(ctx context.Context, db dbq.DBTX, ownerID, accountID string) (bool, error) {
	if accountID == "" {
		return false, nil
	}
	a, err := dbq.New(db).TransactionsAccount(ctx, dbq.TransactionsAccountParams{ID: accountID, UserID: ownerID})
	if errors.Is(err, pgx.ErrNoRows) {
		return false, nil
	}
	return a.IsCard && a.Disabled, err
}

// ErrCardDisabled 是 InsertIncomeExpense 遇到停用信用卡時的錯誤，文字和 Node 相同。
var ErrCardDisabled = errors.New("此信用卡已停用，無法新增刷卡消費")

// IncomeExpenseInput 對應 InsertIncomeExpenseInput。輸入檢查與金額換算由呼叫端先完成，
// 空字串代表沒有。
type IncomeExpenseInput struct {
	OwnerID          string
	Type             string
	TWD              float64 // 不含手續費
	Currency         string
	OriginalAmount   float64
	FXRate           string
	FXFee            float64 // 只有支出且大於 0 時，才另存一筆手續費交易
	Date             string
	CategoryID       string
	AccountID        string
	Note             string
	ExcludeFromStats bool
	AICreated        bool
	ClientRef        string // 離線記帳的重送識別碼，線上新增時留空
}

// IncomeExpenseResult 對應 InsertIncomeExpenseResult，可以直接當成回應內容。
type IncomeExpenseResult struct {
	ID        string  `json:"id"`
	TWD       float64 `json:"twdAmount"`
	FXFee     float64 `json:"fxFee"`
	FeeID     *string `json:"feeId"`
	UpdatedAt int64   `json:"updatedAt"`
	// Inserted 為 false 表示這是重送，資料早已存在。此時不可再發出 Webhook 或寫標籤。
	Inserted bool `json:"inserted"`
}

// FindByClientRef 對應 findExistingByClientRef，沒有這筆或 ref 是空字串時回傳 nil。
func FindByClientRef(ctx context.Context, db dbq.DBTX, ownerID, ref string) (*IncomeExpenseResult, error) {
	if ref == "" {
		return nil, nil
	}
	q := dbq.New(db)
	row, err := q.TransactionsByClientRef(ctx, dbq.TransactionsByClientRefParams{UserID: ownerID, ClientRef: ref})
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	out := &IncomeExpenseResult{ID: row.ID, TWD: row.TwdAmount, UpdatedAt: row.UpdatedAt}
	fee, err := q.TransactionsFeeOf(ctx, dbq.TransactionsFeeOfParams{UserID: ownerID, MainID: row.ID})
	switch {
	case err == nil:
		out.FXFee, out.FeeID = fee.Amount, &fee.ID
	case !errors.Is(err, pgx.ErrNoRows):
		return nil, err
	}
	return out, nil
}

// InsertIncomeExpense 對應 insertIncomeExpenseTransaction。
//
// 同一個 ClientRef 同時送出時只會新增一筆，其餘拿到既有的那一筆，呼叫端的交易仍可繼續使用。
// 不檢查分類與帳戶是否存在，也不發出 Webhook。呼叫端要先 Lock 再檢查，否則檢查之後分類可能被刪除。
func InsertIncomeExpense(ctx context.Context, tx pgx.Tx, nowMS int64, in IncomeExpenseInput) (IncomeExpenseResult, error) {
	if existing, err := FindByClientRef(ctx, tx, in.OwnerID, in.ClientRef); existing != nil || err != nil {
		return deref(existing), err
	}
	if in.Type == "expense" {
		if disabled, err := DisabledCreditCard(ctx, tx, in.OwnerID, in.AccountID); err != nil {
			return IncomeExpenseResult{}, err
		} else if disabled {
			return IncomeExpenseResult{}, ErrCardDisabled
		}
	}
	out := IncomeExpenseResult{ID: ids.New(), TWD: in.TWD, FXFee: in.FXFee, UpdatedAt: nowMS, Inserted: true}
	err := once(ctx, tx, in.ClientRef, func(tx pgx.Tx) error {
		if in.Type == "expense" {
			// 和 Node 一樣在新增之前拿發票鎖。延後到觸發器才拿的話，兩邊重送同一筆時會互相等待。
			if err := invoices.LockChanges(ctx, tx, in.OwnerID); err != nil {
				return err
			}
		}
		q := dbq.New(tx)
		err := q.TransactionsInsert(ctx, dbq.TransactionsInsertParams{
			ID: out.ID, UserID: in.OwnerID, Type: in.Type, TwdAmount: in.TWD, Currency: in.Currency,
			OriginalAmount: in.OriginalAmount, FxRate: in.FXRate, Date: in.Date, CategoryID: optional(in.CategoryID),
			AccountID: optional(in.AccountID), Note: in.Note, ExcludeFromStats: flag(in.ExcludeFromStats),
			ScheduledDate: new(string), AiCreated: flag(in.AICreated), ClientRef: in.ClientRef, NowMs: nowMS,
		})
		if err != nil || in.Type != "expense" || !(in.FXFee > 0) {
			return err
		}
		// 清單依建立時間排序，同一毫秒的兩筆順序不固定，所以手續費固定晚一毫秒。Node 是寫入時再取一次時間。
		feeID, err := InsertFee(ctx, tx, nowMS+1, FeeInput{
			OwnerID: in.OwnerID, MainID: out.ID, Amount: in.FXFee, Date: in.Date, CategoryID: in.CategoryID,
			AccountID: in.AccountID, ExcludeFromStats: in.ExcludeFromStats, AICreated: in.AICreated,
		})
		if err != nil {
			return err
		}
		out.FeeID = &feeID
		return q.TransactionsLink(ctx, dbq.TransactionsLinkParams{LinkedID: feeID, ID: out.ID, UserID: in.OwnerID})
	})
	if store.IsUnique(err) {
		if raced, readErr := FindByClientRef(ctx, tx, in.OwnerID, in.ClientRef); raced != nil || readErr != nil {
			return deref(raced), readErr
		}
	}
	if err != nil {
		return IncomeExpenseResult{}, err
	}
	return out, nil
}

// once 執行 insert。有重送識別碼時包在存檔點裡，撞到唯一索引後呼叫端的交易仍可繼續使用。
func once(ctx context.Context, tx pgx.Tx, ref string, insert func(pgx.Tx) error) error {
	if ref == "" {
		return insert(tx)
	}
	return pgx.BeginFunc(ctx, tx, insert)
}

func deref(r *IncomeExpenseResult) IncomeExpenseResult {
	if r == nil {
		return IncomeExpenseResult{}
	}
	return *r
}

// TransferInput 對應 InsertTransferPairInput。
type TransferInput struct {
	OwnerID        string
	FromAccountID  string
	ToAccountID    string
	FromCurrency   string
	ToCurrency     string
	TWD            float64
	OriginalAmount float64
	FXRate         string
	Date           string
	Note           string
	AICreated      bool
	ClientRef      string // 只寫在轉出那一筆
}

// TransferLeg 對應 TransferLegResult。
type TransferLeg struct {
	ID          string `json:"id"`
	AccountID   string `json:"accountId"`
	ToAccountID string `json:"toAccountId"`
	// Amount 在新增時是原幣金額，重送時是資料庫的台幣金額。兩者不同是 Node 既有的行為。
	Amount    float64 `json:"amount"`
	Currency  string  `json:"currency"`
	Date      string  `json:"date"`
	LinkedID  string  `json:"linkedId"`
	UpdatedAt int64   `json:"updatedAt"`
}

// TransferPair 對應 InsertTransferPairResult。
type TransferPair struct {
	Out TransferLeg `json:"transferOut"`
	In  TransferLeg `json:"transferIn"`
}

// InsertTransferPair 對應 insertTransferPair，重送時回傳既有的兩筆。不檢查帳戶。
func InsertTransferPair(ctx context.Context, tx pgx.Tx, nowMS int64, in TransferInput) (TransferPair, error) {
	if existing, err := findTransfer(ctx, tx, in.OwnerID, in.ClientRef); existing != nil {
		return *existing, err
	} else if err != nil {
		return TransferPair{}, err
	}
	outID, inID := ids.New(), ids.New()
	row := dbq.TransactionsInsertParams{
		UserID: in.OwnerID, TwdAmount: in.TWD, OriginalAmount: in.OriginalAmount, FxRate: in.FXRate, Date: in.Date,
		CategoryID: new(string), Note: in.Note, ScheduledDate: new(string), AiCreated: flag(in.AICreated), NowMs: nowMS,
	}
	err := once(ctx, tx, in.ClientRef, func(tx pgx.Tx) error {
		q := dbq.New(tx)
		row := row
		row.ID, row.Type, row.LinkedID, row.ClientRef = outID, "transfer_out", inID, in.ClientRef
		row.Currency, row.AccountID, row.TransferToAccountID = in.FromCurrency, &in.FromAccountID, in.ToAccountID
		if err := q.TransactionsInsert(ctx, row); err != nil {
			return err
		}
		// 識別碼的唯一索引是 (user_id, client_ref)，兩筆都寫的話第二筆必定失敗。
		row.ID, row.Type, row.LinkedID, row.ClientRef = inID, "transfer_in", outID, ""
		row.Currency, row.AccountID, row.TransferToAccountID = in.ToCurrency, &in.ToAccountID, in.FromAccountID
		return q.TransactionsInsert(ctx, row)
	})
	if store.IsUnique(err) {
		if raced, readErr := findTransfer(ctx, tx, in.OwnerID, in.ClientRef); raced != nil {
			return *raced, readErr
		} else if readErr != nil {
			return TransferPair{}, readErr
		}
	}
	if err != nil {
		return TransferPair{}, err
	}
	return TransferPair{
		Out: TransferLeg{
			ID: outID, AccountID: in.FromAccountID, ToAccountID: in.ToAccountID, Amount: in.OriginalAmount,
			Currency: in.FromCurrency, Date: in.Date, LinkedID: inID, UpdatedAt: nowMS,
		},
		In: TransferLeg{
			ID: inID, AccountID: in.ToAccountID, ToAccountID: in.FromAccountID, Amount: in.OriginalAmount,
			Currency: in.ToCurrency, Date: in.Date, LinkedID: outID, UpdatedAt: nowMS,
		},
	}, nil
}

// findTransfer 對應 findExistingTransferByClientRef。識別碼只在轉出那一筆，轉入要沿著 linked_id 找。
func findTransfer(ctx context.Context, tx pgx.Tx, ownerID, ref string) (*TransferPair, error) {
	if ref == "" {
		return nil, nil
	}
	q := dbq.New(tx)
	out, err := q.TransactionsTransferOut(ctx, dbq.TransactionsTransferOutParams{UserID: ownerID, ClientRef: ref})
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	in, err := q.TransactionsTransferIn(ctx, dbq.TransactionsTransferInParams{UserID: ownerID, ID: deText(out.LinkedID)})
	if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		return nil, err
	}
	if err != nil { // 轉入那一筆已經不在，Node 仍回傳空的轉入資料
		in = dbq.Transaction{LinkedID: out.LinkedID}
	}
	return &TransferPair{Out: leg(out, deText(in.AccountID)), In: leg(in, deText(out.AccountID))}, nil
}

func leg(t dbq.Transaction, toAccountID string) TransferLeg {
	currency := "TWD"
	if t.Currency != nil {
		currency = *t.Currency
	}
	return TransferLeg{
		ID: t.ID, AccountID: deText(t.AccountID), ToAccountID: toAccountID, Amount: t.Amount, Currency: currency,
		Date: t.Date, LinkedID: deText(t.LinkedID), UpdatedAt: deInt(t.UpdatedAt),
	}
}

// optional 把空字串變成 NULL，對應 value || null。
func optional(s string) *string {
	if s == "" {
		return nil
	}
	return &s
}

func deText(s *string) string {
	if s == nil {
		return ""
	}
	return *s
}

func deInt(n *int64) int64 {
	if n == nil {
		return 0
	}
	return *n
}

func flag(b bool) int64 {
	if b {
		return 1
	}
	return 0
}
