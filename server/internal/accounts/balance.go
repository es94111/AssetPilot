package accounts

import (
	"context"
	"errors"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/rates"
)

// Entry 是計算餘額需要的交易欄位，對應 AccountBalanceTransaction。資料庫的 NULL 用零值表示。
type Entry struct {
	Type           string
	Amount         float64 // 台幣
	Currency       string
	OriginalAmount float64
}

// Delta 對應 getAccountTransactionDelta：這筆交易讓帳戶餘額增加多少，以帳戶幣別計。
//
// currency 是已經正規化的帳戶幣別，rate 是它換成台幣的匯率。交易幣別和帳戶相同時用原幣金額，
// 不同時用台幣金額換算。
func Delta(e Entry, currency string, rate float64) float64 {
	amount := e.Amount
	if money.NormalizeCurrency(e.Currency) == currency {
		if e.OriginalAmount > 0 {
			amount = e.OriginalAmount
		}
	} else if currency != "TWD" {
		amount = rates.AtRate(amount, rate)
	}
	switch e.Type {
	case "income", "transfer_in":
		return amount
	case "expense", "transfer_out":
		return -amount
	}
	return 0
}

// Balance 對應 calcBalance：初始餘額加上這個帳戶的所有交易，四捨五入到小數第 2 位。
// m 有這個幣別的匯率時直接採用，不查資料庫，可以是 nil。
func Balance(ctx context.Context, db dbq.DBTX, ownerID, accountID string, initial float64, currency string, m rates.Map) (float64, error) {
	rows, err := dbq.New(db).AccountsEntries(ctx, dbq.AccountsEntriesParams{AccountID: accountID, UserID: ownerID})
	if err != nil {
		return 0, err
	}
	entries := make([]Entry, len(rows))
	for i, row := range rows {
		entries[i] = Entry(row)
	}
	return total(ctx, db, ownerID, initial, currency, entries, m)
}

func total(ctx context.Context, db dbq.DBTX, ownerID string, balance float64, currency string, entries []Entry, m rates.Map) (float64, error) {
	currency = money.NormalizeCurrency(currency)
	rate := 1.0
	if currency != "TWD" && len(entries) > 0 {
		if rate = m[currency]; rate <= 0 {
			var err error
			if rate, err = rates.ToTWD(ctx, db, ownerID, currency); err != nil {
				return 0, err
			}
		}
	}
	return Sum(balance, currency, rate, entries), nil
}

// Sum 是 calcBalance 的計算部分。currency 是正規化後的帳戶幣別，rate 是它換成台幣的匯率。
func Sum(initial float64, currency string, rate float64, entries []Entry) float64 {
	for _, e := range entries {
		initial += Delta(e, currency, rate)
	}
	return money.Round2(initial)
}

// FeeInput 是計算國外刷卡手續費的條件。
type FeeInput struct {
	AccountID string // 空字串代表沒有帳戶
	Currency  string
	TWDBase   float64 // 還沒加手續費的台幣金額
	Client    any     // 請求內容的 fxFee，沒送或 null 時傳 nil
}

// OverseasFee 對應 resolveOverseasFee，回傳台幣整數。
//
// 使用者有填手續費（包括 0）就直接採用。否則只有信用卡的外幣交易、而且卡片設定了海外手續費率時
// 才自動計算。
func OverseasFee(ctx context.Context, db dbq.DBTX, ownerID string, in FeeInput) (float64, error) {
	if in.Client != nil && jsin.Trim(text(in.Client)) != "" {
		fee := jsin.Number(in.Client)
		if !(fee > 0) { // 包含看不懂的內容
			return 0, nil
		}
		return money.JSRound(fee), nil
	}
	if in.AccountID == "" || money.NormalizeCurrency(in.Currency) == "TWD" {
		return 0, nil
	}
	card, err := dbq.New(db).AccountsFee(ctx, dbq.AccountsFeeParams{ID: in.AccountID, UserID: ownerID})
	if errors.Is(err, pgx.ErrNoRows) {
		return 0, nil
	}
	if err != nil {
		return 0, err
	}
	rate := deref(card.OverseasFeeRate)
	if rate <= 0 || (deref(card.Category) != CreditCard && deref(card.AccountType) != creditCardType) {
		return 0, nil
	}
	return max(0, money.JSRound(float64(in.TWDBase*rate)/100)), nil
}
