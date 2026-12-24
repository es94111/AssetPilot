package stocks

import (
	"context"
	"errors"
	"math"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/money"
)

// InputError 是輸入不合理，文字和 Node 相同，會直接回給使用者。狀態碼由各 API 決定。
type InputError string

func (e InputError) Error() string { return string(e) }

// Settings 對應 StockSettings，也是 GET /api/stock-settings 的回應內容。
type Settings struct {
	FeeRate            float64 `json:"feeRate"`
	FeeDiscount        float64 `json:"feeDiscount"`
	FeeMinLot          float64 `json:"feeMinLot"`
	FeeMinOdd          float64 `json:"feeMinOdd"`
	SellTaxRateStock   float64 `json:"sellTaxRateStock"`
	SellTaxRateETF     float64 `json:"sellTaxRateEtf"`
	SellTaxRateWarrant float64 `json:"sellTaxRateWarrant"`
	SellTaxMin         float64 `json:"sellTaxMin"`
}

// DefaultSettings 對應 DEFAULT_STOCK_SETTINGS。
func DefaultSettings() Settings {
	return Settings{
		FeeRate: 0.001425, FeeDiscount: 1, FeeMinLot: 20, FeeMinOdd: 1,
		SellTaxRateStock: 0.003, SellTaxRateETF: 0.001, SellTaxRateWarrant: 0.001, SellTaxMin: 1,
	}
}

// LoadSettings 對應 getStockSettings，還沒有設定時是預設值。欄位是 NULL 時和 Node 一樣當成 0。
func LoadSettings(ctx context.Context, db dbq.DBTX, ownerID string) (Settings, error) {
	row, err := dbq.New(db).StockTradesSettings(ctx, ownerID)
	if errors.Is(err, pgx.ErrNoRows) {
		return DefaultSettings(), nil
	}
	if err != nil {
		return Settings{}, err
	}
	return Settings{
		FeeRate: value(row.FeeRate), FeeDiscount: value(row.FeeDiscount),
		FeeMinLot: float64(value(row.FeeMinLot)), FeeMinOdd: float64(value(row.FeeMinOdd)),
		SellTaxRateStock: value(row.SellTaxRateStock), SellTaxRateETF: value(row.SellTaxRateEtf),
		SellTaxRateWarrant: value(row.SellTaxRateWarrant), SellTaxMin: float64(value(row.SellTaxMin)),
	}, nil
}

func value[T any](p *T) T {
	if p == nil {
		var zero T
		return zero
	}
	return *p
}

// NormalizeSettings 對應 normalizeStockSettingsInput。沒送或看不懂的欄位沿用 current，
// 送 null 或空字串則是 0。超出範圍時回傳 InputError，Node 的 API 用 400 回覆。
func NormalizeSettings(body jsin.Body, current Settings) (Settings, error) {
	number := func(name string, fallback float64) float64 {
		v, ok := body[name]
		n := jsin.Number(v)
		if !ok || math.IsNaN(n) || math.IsInf(n, 0) {
			return fallback
		}
		if n == 0 {
			return 0 // JSON.stringify(-0) 是 0
		}
		return n
	}
	s := Settings{
		FeeRate:            number("feeRate", current.FeeRate),
		FeeDiscount:        number("feeDiscount", current.FeeDiscount),
		FeeMinLot:          money.JSRound(number("feeMinLot", current.FeeMinLot)),
		FeeMinOdd:          money.JSRound(number("feeMinOdd", current.FeeMinOdd)),
		SellTaxRateStock:   number("sellTaxRateStock", current.SellTaxRateStock),
		SellTaxRateETF:     number("sellTaxRateEtf", current.SellTaxRateETF),
		SellTaxRateWarrant: number("sellTaxRateWarrant", current.SellTaxRateWarrant),
		SellTaxMin:         money.JSRound(number("sellTaxMin", current.SellTaxMin)),
	}
	between := func(v, high float64) bool { return v >= 0 && v <= high }
	switch {
	case !(s.FeeRate > 0 && s.FeeRate <= 0.02):
		return Settings{}, InputError("券商手續費率需介於 0 ~ 0.02")
	case !(s.FeeDiscount > 0 && s.FeeDiscount <= 1):
		return Settings{}, InputError("手續費折扣需介於 0 ~ 1")
	case !between(s.FeeMinLot, 1000):
		return Settings{}, InputError("整股最低手續費需介於 0 ~ 1000")
	case !between(s.FeeMinOdd, 1000):
		return Settings{}, InputError("零股最低手續費需介於 0 ~ 1000")
	case !between(s.SellTaxRateStock, 0.02):
		return Settings{}, InputError("一般股票賣出稅率需介於 0 ~ 0.02")
	case !between(s.SellTaxRateETF, 0.02):
		return Settings{}, InputError("ETF 賣出稅率需介於 0 ~ 0.02")
	case !between(s.SellTaxRateWarrant, 0.02):
		return Settings{}, InputError("權證賣出稅率需介於 0 ~ 0.02")
	case !between(s.SellTaxMin, 100):
		return Settings{}, InputError("賣出交易稅最低金額需介於 0 ~ 100")
	}
	return s, nil
}
