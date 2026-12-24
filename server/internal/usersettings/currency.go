// Package usersettings 讀寫個人偏好設定。設定跟著登入的人，不跟著帳本。
package usersettings

import (
	"cmp"
	"context"
	"errors"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/money"
)

const fallbackCurrency = "TWD"

// Currency 對應 getOrCreateUserCurrencySettings 的結果。Pinned 是資料庫裡的 JSON 陣列文字。
type Currency struct {
	Pinned    string
	Default   string
	UpdatedAt int64
}

// NormalizeDefaultCurrency 對應 normalizeUserDefaultCurrency，不存在的幣別改用 TWD。
func NormalizeDefaultCurrency(code string) string {
	if code = money.ParseCurrency(code); code != "" && money.ValidCurrency(code) {
		return code
	}
	return fallbackCurrency
}

// LoadCurrency 對應 getOrCreateUserCurrencySettings。沒有設定時建立一筆，預設幣別無效時順便修正。
//
// 因為可能寫入，不能在 store.ReadSnapshot 裡呼叫。報表要在開始快照之前先取得。
func LoadCurrency(ctx context.Context, db dbq.DBTX, userID string, nowMS int64) (Currency, error) {
	q := dbq.New(db)
	row, err := q.UsersettingsCurrency(ctx, userID)
	if errors.Is(err, pgx.ErrNoRows) {
		if err := q.UsersettingsInsertCurrency(ctx, dbq.UsersettingsInsertCurrencyParams{UserID: userID, UpdatedAt: &nowMS}); err != nil {
			return Currency{}, err
		}
		row, err = q.UsersettingsCurrency(ctx, userID) // 同時有人建立時，以先寫入的為準
	}
	if err != nil {
		return Currency{}, err
	}
	out := Currency{Pinned: `["TWD"]`}
	if row.PinnedCurrencies != nil {
		out.Pinned = cmp.Or(*row.PinnedCurrencies, out.Pinned)
	}
	if row.UpdatedAt != nil {
		out.UpdatedAt = *row.UpdatedAt
	}
	current := ""
	if row.DefaultCurrency != nil {
		current = *row.DefaultCurrency
	}
	if out.Default = NormalizeDefaultCurrency(current); out.Default == current {
		return out, nil
	}
	out.UpdatedAt = nowMS
	n, err := q.UsersettingsRepairDefaultCurrency(ctx, dbq.UsersettingsRepairDefaultCurrencyParams{
		DefaultCurrency: &out.Default, UpdatedAt: &nowMS, UserID: userID, Previous: row.DefaultCurrency,
	})
	if err != nil {
		return Currency{}, err
	}
	if n == 0 { // 使用者剛好存了新的設定，以他的為準
		return LoadCurrency(ctx, db, userID, nowMS)
	}
	return out, nil
}
