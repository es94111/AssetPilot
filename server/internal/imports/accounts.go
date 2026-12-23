package imports

import (
	"context"
	"math"
	"strconv"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/accounts"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/userdefaults"
)

// simpleBody 是帳戶與分類匯入的回應，warnings 一定是空的。
type simpleBody struct {
	Imported int        `json:"imported"`
	Skipped  int        `json:"skipped"`
	Errors   []rowError `json:"errors"`
	Warnings []string   `json:"warnings"`
}

func simpleResult(rows, imported int, bad *rejected) result {
	return result{
		body:      simpleBody{Imported: imported, Skipped: bad.skipped, Errors: bad.shown()},
		processed: rows,
		audit:     successAudit{Rows: rows, Imported: imported, Skipped: bad.skipped, Errors: len(bad.errors)},
	}
}

type accountRow struct {
	id, name, category, accountType, currency, icon, note string
	balance, overseasFee                                  string // NUMERIC 的文字，overseasFee 空白是 NULL
	excluded, active                                      int64
	closingDay                                            string // 空白是 NULL
	linkedName, linkedID                                  string
}

// importAccounts 對應 POST /api/accounts/import。
func importAccounts(ctx context.Context, tx pgx.Tx, j *job) (result, error) {
	if err := store.LockOwner(ctx, tx, "accounts", j.ownerID); err != nil {
		return result{}, err
	}
	q := dbq.New(tx)
	existing, err := q.ImportsAccounts(ctx, j.ownerID)
	if err != nil {
		return result{}, err
	}
	byName := make(map[string]string, len(existing))
	for _, a := range existing {
		byName[jsin.Trim(a.Name)] = a.ID
	}
	var bad rejected
	rows, err := parseAccounts(j.rows, byName, &bad)
	if err != nil {
		return result{}, err
	}

	j.stage = PhaseWriting
	// 連結的銀行帳戶可以在同一份檔案的任何一列，所以先全部編號再查找。
	for i := range rows {
		rows[i].id = ids.New()
		byName[rows[i].name] = rows[i].id
	}
	for i := range rows {
		if a := &rows[i]; a.linkedName != a.name {
			a.linkedID = byName[a.linkedName]
		}
	}
	err = j.inBatches(len(rows), func(lo, hi int) error {
		part := rows[lo:hi]
		return q.ImportsInsertAccounts(ctx, dbq.ImportsInsertAccountsParams{
			UserID: j.ownerID, CreatedAt: userdefaults.Today(j.now), UpdatedAt: j.now.UnixMilli(),
			Ids:              column(part, func(a accountRow) string { return a.id }),
			Names:            column(part, func(a accountRow) string { return a.name }),
			Categories:       column(part, func(a accountRow) string { return a.category }),
			AccountTypes:     column(part, func(a accountRow) string { return a.accountType }),
			InitialBalances:  column(part, func(a accountRow) string { return a.balance }),
			Currencies:       column(part, func(a accountRow) string { return a.currency }),
			Icons:            column(part, func(a accountRow) string { return a.icon }),
			Excluded:         column(part, func(a accountRow) int64 { return a.excluded }),
			LinkedBankIds:    column(part, func(a accountRow) string { return a.linkedID }),
			OverseasFeeRates: column(part, func(a accountRow) string { return a.overseasFee }),
			Notes:            column(part, func(a accountRow) string { return a.note }),
			Active:           column(part, func(a accountRow) int64 { return a.active }),
			ClosingDays:      column(part, func(a accountRow) string { return a.closingDay }),
		})
	})
	return simpleResult(len(j.rows), len(rows), &bad), err
}

// parseAccounts 檢查每一列。已有同名帳戶，或同一份檔案前面已經有了，都直接略過，不算錯誤。
func parseAccounts(rows []any, existing map[string]string, bad *rejected) ([]accountRow, error) {
	var out []accountRow
	inFile := map[string]bool{}
	for i, row := range rows {
		if row == nil {
			return nil, nullRowError{"name"}
		}
		name := jsin.Trim(jsin.Text(cell(row, "name", "帳戶名稱")))
		if name == "" {
			bad.add(i, "帳戶名稱為空")
			continue
		}
		if _, ok := existing[name]; ok || inFile[name] {
			bad.skipped++
			continue
		}
		accountType := jsin.Trim(jsin.Text(cell(row, "accountType", "account_type", "帳戶類型")))
		category := importedCategory(jsin.Trim(jsin.Text(cell(row, "category", "類別"))), accountType)
		if accountType == "" {
			accountType = accounts.TypeFromCategory(category)
		}
		var n numbers
		balance := n.or(cell(row, "initialBalance", "initial_balance", "初始餘額"), 0)
		feeCell := cell(row, "overseasFeeRate", "overseas_fee_rate", "海外手續費率")
		fee := n.or(feeCell, 0)
		if n.problem != "" {
			bad.add(i, n.problem)
			continue
		}
		if !finite(balance) || !finite(fee) || fee < 0 || fee > 100 {
			bad.add(i, "初始餘額與海外手續費率必須為有限且在允許範圍內的數值")
			continue
		}
		dayCell := cell(row, "statementClosingDay", "statement_closing_day", "結帳日")
		day := accounts.ParseClosingDay(dayCell)
		if dayCell != "" && day == nil {
			bad.add(i, "結帳日須為 1~31")
			continue
		}
		a := accountRow{
			name: name, category: category, accountType: accountType, balance: numeric(balance),
			currency:   money.NormalizeCurrency(textOr(cell(row, "currency", "幣別"), "TWD")),
			icon:       accounts.NormalizeIcon(textOr(cell(row, "icon", "圖示"), "fa-wallet")),
			excluded:   parseBool(cell(row, "excludeFromTotal", "exclude_from_total", "排除總資產")),
			linkedName: jsin.Trim(jsin.Text(cell(row, "linkedBankName", "linked_bank_name", "連結銀行帳戶"))),
			note:       textOr(cell(row, "note", "備註"), ""),
			active:     1 - parseBool(cell(row, "inactive", "停用")), // 舊檔案沒有這一欄，當成啟用
		}
		if day != nil {
			a.closingDay = strconv.FormatInt(*day, 10)
		}
		if feeCell != "" {
			a.overseasFee = numeric(fee)
		}
		inFile[name] = true
		out = append(out, a)
	}
	return out, nil
}

// importedCategory 對應 normalizeImportedCategory，類別可以是代碼或中文名稱。
func importedCategory(value, accountType string) string {
	switch value {
	case "證券帳戶", "銀行", "信用卡", "現金", "虛擬錢包", "虛擬":
		return accounts.CategoryFromType(value)
	case "電子錢包":
		return accounts.VirtualWallet
	}
	return accounts.CategoryOf(value, accountType)
}

func finite(f float64) bool { return !math.IsNaN(f) && !math.IsInf(f, 0) }
