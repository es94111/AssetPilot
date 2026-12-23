package transactions

import (
	"context"
	"errors"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
)

var errPending = errors.New("尚未完成")

// Lock 依固定順序拿帳戶、分類、交易三把擁有者鎖。寫入交易前先呼叫，之後才讀資料。
// 同時需要 recurring 鎖的呼叫端請自己依共用說明的順序逐一上鎖。
func Lock(ctx context.Context, tx pgx.Tx, ownerID string) error { return errPending }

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
	return "", errPending
}

// DisabledCreditCard 對應 isDisabledCreditCard。accountID 是空字串或不存在時回傳 false。
func DisabledCreditCard(ctx context.Context, db dbq.DBTX, ownerID, accountID string) (bool, error) {
	return false, errPending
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
	return nil, errPending
}

// InsertIncomeExpense 對應 insertIncomeExpenseTransaction。
//
// 同一個 ClientRef 同時送出時只會新增一筆，其餘拿到既有的那一筆，呼叫端的交易仍可繼續使用。
// 不檢查分類與帳戶是否存在，也不發出 Webhook。
func InsertIncomeExpense(ctx context.Context, tx pgx.Tx, nowMS int64, in IncomeExpenseInput) (IncomeExpenseResult, error) {
	return IncomeExpenseResult{}, errPending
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
	return TransferPair{}, errPending
}
