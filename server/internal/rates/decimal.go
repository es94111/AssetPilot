package rates

import (
	"context"

	"github.com/cockroachdb/apd/v3"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/money"
)

// Decimal 對應 new Decimal(getExchangeRateToTwdAsDecimal(...))，給不能先轉成浮點數的計算使用。
// 不檢查匯率是否大於 0。資料庫存了看不懂的匯率時回傳錯誤。
func Decimal(ctx context.Context, db dbq.DBTX, ownerID, currency string) (*apd.Decimal, error) {
	currency = money.NormalizeCurrency(currency)
	if currency == "TWD" {
		return apd.New(1, 0), nil
	}
	value, err := text(ctx, db, ownerID, currency)
	if err != nil {
		return nil, err
	}
	return money.ParseDecimal(value)
}
