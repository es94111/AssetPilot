package dashboard

import (
	"context"

	"github.com/es94111/AssetPilot/server/internal/accounts"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/rates"
	"github.com/es94111/AssetPilot/server/internal/reports"
)

// bankAccount 是計入總資產的銀行帳戶。
type bankAccount struct {
	currency string
	rate     float64 // 換成台幣的匯率
}

// bankStatus 對應 getBankStatusAsOf 的結果，餘額是台幣整數。
type bankStatus struct {
	balance  float64 // 目前餘額，包含日期在未來的交易
	forecast float64 // 只算到指定日期為止的交易
	accounts map[string]bankAccount
}

// loadBankStatus 對應 getBankStatusAsOf。
//
// Node 每個帳戶查詢一次，結果超過 64 MiB 時改用欄位較少的查詢，兩種寫法的答案相同。
// 這裡一次讀出所有帳戶需要的欄位，沒有大小限制，所以不需要第二種寫法。
func loadBankStatus(ctx context.Context, db dbq.DBTX, ownerID, today string) (bankStatus, error) {
	status := bankStatus{accounts: map[string]bankAccount{}}
	q := dbq.New(reports.NodePlan(db))
	rows, err := q.DashboardBankAccounts(ctx, ownerID)
	if err != nil || len(rows) == 0 {
		return status, err
	}
	table, err := rates.Load(ctx, db, ownerID)
	if err != nil {
		return status, err
	}
	ids := make([]string, len(rows))
	for i, a := range rows {
		ids[i] = a.ID
		currency := money.NormalizeCurrency(deref(a.Currency))
		if table[currency] <= 0 { // 使用者沒有設定，採用內建的匯率
			if table[currency], err = rates.ToTWD(ctx, db, ownerID, currency); err != nil {
				return status, err
			}
		}
		status.accounts[a.ID] = bankAccount{currency, table[currency]}
	}
	entries, err := q.DashboardBankEntries(ctx, dbq.DashboardBankEntriesParams{ThroughDate: today, UserID: ownerID, AccountIds: ids})
	if err != nil {
		return status, err
	}
	type balance struct{ all, included float64 }
	balances := make(map[string]*balance, len(rows))
	for _, a := range rows {
		balances[a.ID] = &balance{deref(a.InitialBalance), deref(a.InitialBalance)}
	}
	for _, e := range entries {
		account, b := status.accounts[e.AccountID], balances[e.AccountID]
		delta := accounts.Delta(accounts.Entry{Type: e.Type, Amount: e.Amount, Currency: e.Currency, OriginalAmount: e.OriginalAmount}, account.currency, account.rate)
		b.all += delta
		if e.Included {
			b.included += delta
		}
	}
	for _, id := range ids {
		b, rate := balances[id], status.accounts[id].rate
		// 顯示的餘額先取兩位小數再換算，預測用的不捨入。
		status.balance += float64(money.Round2(b.all) * rate)
		status.forecast += float64(b.included * rate)
	}
	status.balance, status.forecast = money.JSRound(status.balance), money.JSRound(status.forecast)
	return status, nil
}
