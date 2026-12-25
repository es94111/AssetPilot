package accounts

import (
	"cmp"
	"context"
	"encoding/json/v2"
	"errors"
	"math"
	"slices"

	"github.com/cockroachdb/apd/v3"
	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/rates"
)

// LockRepayment 取得還款需要的鎖。寫入還款時要先呼叫，再讀付款帳戶、CollectPayableCards、
// ComputeRepayment、ExecuteRepayment，全部放在同一個交易裡。Node 在交易外先算欠款，
// 同時送出兩次會超額還款。只試算、不寫入時不必上鎖。
func LockRepayment(ctx context.Context, tx pgx.Tx, ownerID string) error {
	return lock(ctx, tx, ownerID, "accounts", "transactions")
}

// PayableCard 是一張有欠款的信用卡。
type PayableCard struct {
	ID       string `json:"id"`
	Name     string `json:"name"`
	Currency string `json:"currency"`
	// Debt 是換成付款帳戶幣別的欠款，至少 1 元的整數。
	Debt float64 `json:"debt"`
	// DebtInCardCurrency 是卡片幣別的欠款，只用來顯示與計算還款後餘額。
	DebtInCardCurrency float64 `json:"debtInCardCurrency"`

	createdAt string
}

// CollectPayableCards 對應 collectPayableCards：列出由 fromAccountID 扣款而且有欠款的信用卡，
// 依建立日期、ID 排序。付款帳戶不是銀行時沒有卡片。
func CollectPayableCards(ctx context.Context, db dbq.DBTX, ownerID, fromAccountID, fromCurrency string) ([]PayableCard, error) {
	rows, err := dbq.New(db).AccountsPayableCards(ctx, dbq.AccountsPayableCardsParams{UserID: ownerID, PayerID: fromAccountID})
	if err != nil {
		return nil, err
	}
	payer := money.NormalizeCurrency(fromCurrency)
	cards := []PayableCard{}
	for _, row := range rows {
		currency := money.NormalizeCurrency(deref(row.Currency))
		balance, err := Balance(ctx, db, ownerID, row.ID, deref(row.InitialBalance), currency, nil)
		if err != nil {
			return nil, err
		}
		if balance >= 0 {
			continue
		}
		card := PayableCard{ID: row.ID, Name: row.Name, Currency: currency, DebtInCardCurrency: -balance, createdAt: deref(row.CreatedAt)}
		if card.Debt, err = debtInPayerCurrency(ctx, db, ownerID, card, payer); err != nil {
			return nil, err
		}
		cards = append(cards, card)
	}
	slices.SortFunc(cards, func(a, b PayableCard) int {
		return cmp.Or(cmp.Compare(a.createdAt, b.createdAt), cmp.Compare(a.ID, b.ID))
	})
	return cards, nil
}

func debtInPayerCurrency(ctx context.Context, db dbq.DBTX, ownerID string, card PayableCard, payer string) (float64, error) {
	debt, err := new(apd.Decimal).SetFloat64(card.DebtInCardCurrency)
	if err != nil {
		return 0, err
	}
	if card.Currency != payer {
		from, err := rates.Decimal(ctx, db, ownerID, card.Currency)
		if err != nil {
			return 0, err
		}
		to, err := rates.Decimal(ctx, db, ownerID, payer)
		if err != nil {
			return 0, err
		}
		c := apd.MakeErrDecimal(money.Default)
		c.Mul(debt, debt, from)
		c.Quo(debt, debt, to)
		if err := c.Err(); err != nil {
			return 0, err
		}
	}
	if debt, err = money.RoundPlaces(debt, 0); err != nil {
		return 0, err
	}
	whole, err := debt.Float64()
	return max(1, whole), err // 有欠款就要分到錢，不能是 0
}

// AllocationDetail 是一張卡的分配結果與換算明細。要輸出時用 Public，不要洩漏匯率等內部欄位。
type AllocationDetail struct {
	Card         PayableCard
	Amount       float64 // 付款帳戶幣別的整數
	InOriginal   float64 // 卡片幣別
	BalanceAfter float64 // 卡片幣別，還款後的餘額

	out, in rates.Conversion
}

// PublicAllocation 是 API 與 MCP 共用的分配結果。
type PublicAllocation struct {
	CardID               string  `json:"cardId"`
	CardName             string  `json:"cardName"`
	CardCurrency         string  `json:"cardCurrency"`
	Amount               float64 `json:"amount"`
	AmountInCardCurrency float64 `json:"amountInCardCurrency"`
	BalanceAfter         float64 `json:"balanceAfter"`
}

// Public 轉成可以輸出的欄位。
func (d AllocationDetail) Public() PublicAllocation {
	return PublicAllocation{d.Card.ID, d.Card.Name, d.Card.Currency, d.Amount, d.InOriginal, d.BalanceAfter}
}

// ComputeRepayment 對應 computeRepaymentAllocation，依欠款比例分配總金額並換算成卡片幣別。只讀取匯率，不寫入。
//
// total 必須是正整數，而且不小於卡片張數。換算後不到 0.01 元等情況會回傳 rates.InputError。
func ComputeRepayment(ctx context.Context, db dbq.DBTX, ownerID, fromCurrency string, total float64, cards []PayableCard) ([]AllocationDetail, error) {
	paid, err := new(apd.Decimal).SetFloat64(total)
	if err != nil {
		return nil, err
	}
	shares := make([]AllocationCard, len(cards))
	for i, card := range cards {
		debt, err := new(apd.Decimal).SetFloat64(card.Debt)
		if err != nil {
			return nil, err
		}
		shares[i] = AllocationCard{ID: card.ID, Debt: debt}
	}
	allocated, err := AllocateRepayment(paid, shares)
	if err != nil {
		return nil, err
	}
	details := make([]AllocationDetail, len(cards))
	for i, card := range cards {
		d := AllocationDetail{Card: card, Amount: float64(allocated[i].Amount)}
		if d.out, err = rates.Convert(ctx, db, ownerID, d.Amount, fromCurrency, ""); err != nil {
			return nil, err
		}
		d.InOriginal = d.Amount
		if card.Currency != fromCurrency {
			if d.InOriginal, err = rates.FromTWD(ctx, db, ownerID, d.out.TWD, card.Currency, nil); err != nil {
				return nil, err
			}
		}
		if d.in, err = rates.Convert(ctx, db, ownerID, d.InOriginal, card.Currency, ""); err != nil {
			return nil, err
		}
		if d.BalanceAfter, err = subtract(d.InOriginal, card.DebtInCardCurrency); err != nil {
			return nil, err
		}
		details[i] = d
	}
	return details, nil
}

// subtract 用十進位相減，避免 0.3 - 0.1 這類誤差出現在餘額裡。
func subtract(a, b float64) (float64, error) {
	var x, y apd.Decimal
	if _, err := x.SetFloat64(a); err != nil {
		return 0, err
	}
	if _, err := y.SetFloat64(b); err != nil {
		return 0, err
	}
	if _, err := money.Default.Sub(&x, &x, &y); err != nil {
		return 0, err
	}
	return x.Float64()
}

// 還款金額的輸入方式，存在 credit_card_repayment_summaries.input_mode。
const (
	InputTotal       = "total"
	InputLegacyItems = "legacy_items"
)

// RepaymentOrder 是 ExecuteRepayment 的參數。Details 是同一個交易裡 ComputeRepayment 的結果。
type RepaymentOrder struct {
	OwnerID         string
	FromAccountID   string
	FromAccountName string
	FromCurrency    string // 已經正規化
	Date            string // YYYY-MM-DD
	Total           float64
	InputMode       string
	Details         []AllocationDetail
	AICreated       bool // 由 MCP 建立時為 true
	// SummaryID 是摘要的識別碼，留空時自動產生。同一次還款的重送用 RepaymentID，才找得到第一次的結果。
	SummaryID string
}

// RepaymentResult 對應 ExecuteRepaymentResult。
type RepaymentResult struct {
	SummaryID   string
	Allocations []PublicAllocation
}

// repaymentSnapshot 是摘要裡保存的分配明細。欄位名稱與順序都和 Node 寫入的相同。
type repaymentSnapshot struct {
	CardID               string  `json:"cardId"`
	CardName             string  `json:"cardName"`
	CardCurrency         string  `json:"cardCurrency"`
	Amount               float64 `json:"amount"`
	AmountInCardCurrency float64 `json:"amountInCardCurrency"`
	DebtAtWrite          float64 `json:"debtAtWrite"`
	TransferOutID        string  `json:"transferOutId"`
	TransferInID         string  `json:"transferInId"`
	// BalanceAfter 是當時回傳的還款後餘額，重送時才能回傳一樣的結果。只有帶 clientRef 的還款才有。
	BalanceAfter *float64 `json:"balanceAfter,omitempty"`
}

// ExecuteRepayment 對應 executeRepayment，每張卡寫入轉出、轉入各一筆，再寫一筆摘要。
// 必須先呼叫 LockRepayment，並在上鎖後才算出 Details。
func ExecuteRepayment(ctx context.Context, tx pgx.Tx, o RepaymentOrder, nowMS int64) (RepaymentResult, error) {
	q := dbq.New(tx)
	result := RepaymentResult{SummaryID: cmp.Or(o.SummaryID, ids.New()), Allocations: []PublicAllocation{}}
	snapshots := []repaymentSnapshot{}
	for _, d := range o.Details {
		out := dbq.AccountsInsertRepaymentEntryParams{
			ID: ids.New(), UserID: o.OwnerID, Type: "transfer_out", TwdAmount: d.out.TWD, Currency: &o.FromCurrency,
			OriginalAmount: &d.out.OriginalAmount, FxRate: &d.out.FxRate, Date: o.Date,
			AccountID: &o.FromAccountID, TransferToAccountID: &d.Card.ID, RepaymentSummaryID: &result.SummaryID,
			AiCreated: *flag(o.AICreated), NowMs: nowMS,
		}
		in := out
		in.ID, in.Type, in.TwdAmount, in.Currency = ids.New(), "transfer_in", d.in.TWD, &d.Card.Currency
		in.OriginalAmount, in.FxRate = &d.in.OriginalAmount, &d.in.FxRate
		in.AccountID, in.TransferToAccountID = out.TransferToAccountID, out.AccountID
		out.LinkedID, in.LinkedID = &in.ID, &out.ID
		for _, entry := range []dbq.AccountsInsertRepaymentEntryParams{out, in} {
			if err := q.AccountsInsertRepaymentEntry(ctx, entry); err != nil {
				return RepaymentResult{}, err
			}
		}
		snapshot := repaymentSnapshot{
			CardID: d.Card.ID, CardName: d.Card.Name, CardCurrency: d.Card.Currency, Amount: d.Amount, AmountInCardCurrency: d.InOriginal,
			DebtAtWrite: d.Card.Debt, TransferOutID: out.ID, TransferInID: in.ID,
		}
		if o.SummaryID != "" {
			snapshot.BalanceAfter = &d.BalanceAfter
		}
		snapshots = append(snapshots, snapshot)
		result.Allocations = append(result.Allocations, d.Public())
	}
	allocations, err := json.Marshal(snapshots)
	if err != nil {
		return RepaymentResult{}, err
	}
	return result, q.AccountsInsertRepaymentSummary(ctx, dbq.AccountsInsertRepaymentSummaryParams{
		ID: result.SummaryID, UserID: o.OwnerID, Date: o.Date, FromAccountID: o.FromAccountID,
		FromAccountName: o.FromAccountName, FromCurrency: o.FromCurrency, TotalAmount: o.Total,
		InputMode: o.InputMode, Allocations: string(allocations), NowMs: nowMS,
	})
}

// RepaymentID 是帶 clientRef 的還款摘要。不用交易的 client_ref 記，因為刪掉那筆交易以後就認不出重送了。
func RepaymentID(ownerID, clientRef string) string {
	return ids.FromRef("credit-card-repayment", ownerID, clientRef)
}

// BookedRepayment 是已經寫入的還款，內容是第一次的結果，不受之後的修改或刪除影響。
type BookedRepayment struct {
	RepaymentResult
	Date, FromAccountID, Currency string
	Total                         float64
}

// FindRepayment 找出已經寫入的還款，沒有時是 nil。要在 LockRepayment 之後呼叫，同時送出的兩次才會有先後。
func FindRepayment(ctx context.Context, tx pgx.Tx, ownerID, summaryID string) (*BookedRepayment, error) {
	s, err := dbq.New(tx).AccountsRepaymentSummary(ctx, dbq.AccountsRepaymentSummaryParams{ID: summaryID, UserID: ownerID})
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	var snapshots []repaymentSnapshot
	if err := json.Unmarshal([]byte(s.Allocations), &snapshots); err != nil {
		return nil, err
	}
	out := &BookedRepayment{RepaymentResult{s.ID, []PublicAllocation{}}, s.Date, s.FromAccountID, s.FromCurrency, s.TotalAmount}
	for _, a := range snapshots {
		out.Allocations = append(out.Allocations, PublicAllocation{a.CardID, a.CardName, a.CardCurrency, a.Amount, a.AmountInCardCurrency, deref(a.BalanceAfter)})
	}
	return out, nil
}

// AllocationStatus 是還款摘要裡一張卡的現況。
type AllocationStatus struct {
	CardID               string  `json:"cardId"`
	CardName             string  `json:"cardName"`
	CardCurrency         string  `json:"cardCurrency"`
	Amount               float64 `json:"amount"`
	AmountInCardCurrency float64 `json:"amountInCardCurrency"`
	Status               string  `json:"status"` // intact、modified 或 deleted
}

const amountTolerance = 0.005

// EvaluateRepayment 對應 evaluateRepaymentSummary：比對摘要和現有交易，找出事後被修改或刪除的還款。
// 三個字串是摘要的 date、from_account_id 與 allocations。任何一張卡不是 intact 時 stale 為 true。
func EvaluateRepayment(ctx context.Context, db dbq.DBTX, ownerID, date, fromAccountID, allocations string) (cards []AllocationStatus, stale bool, err error) {
	var snapshots []repaymentSnapshot
	if json.Unmarshal([]byte(allocations), &snapshots) != nil {
		snapshots = nil // 看不懂的摘要當成沒有明細
	}
	var wanted []string
	for _, s := range snapshots {
		wanted = append(wanted, s.TransferOutID, s.TransferInID)
	}
	rows, err := dbq.New(db).AccountsRepaymentEntries(ctx, dbq.AccountsRepaymentEntriesParams{Ids: wanted, UserID: ownerID})
	if err != nil {
		return nil, false, err
	}
	entries := map[string]dbq.AccountsRepaymentEntriesRow{}
	for _, row := range rows {
		entries[row.ID] = row
	}
	cards = []AllocationStatus{}
	for _, s := range snapshots {
		out, hasOut := entries[s.TransferOutID]
		in, hasIn := entries[s.TransferInID]
		status := "intact"
		switch {
		case !hasOut || !hasIn:
			status = "deleted"
		case out.Date != date || in.Date != date,
			out.AccountID != fromAccountID || out.TransferToAccountID != s.CardID,
			in.AccountID != s.CardID,
			math.Abs(out.OriginalAmount-s.Amount) >= amountTolerance,
			math.Abs(in.OriginalAmount-s.AmountInCardCurrency) >= amountTolerance:
			status = "modified"
		}
		stale = stale || status != "intact"
		cards = append(cards, AllocationStatus{s.CardID, s.CardName, s.CardCurrency, s.Amount, s.AmountInCardCurrency, status})
	}
	return cards, stale, nil
}
