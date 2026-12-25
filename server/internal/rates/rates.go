// Package rates 查詢使用者的匯率並換算台幣，對應 lib/accountHelpers.ts 的匯率函式。
package rates

import (
	"context"
	"errors"
	"math"

	"github.com/cockroachdb/apd/v3"
	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/money"
)

// Map 是各幣別換成台幣的匯率，一定有 TWD。
type Map map[string]float64

// Load 對應 getUserExchangeRateMap，只有使用者設定過的幣別，不含內建的預設匯率。
func Load(ctx context.Context, db dbq.DBTX, ownerID string) (Map, error) {
	rows, err := dbq.New(db).RatesForUser(ctx, ownerID)
	if err != nil {
		return nil, err
	}
	m := Map{}
	for _, row := range rows {
		if rate := jsin.Number(row.RateToTwd); rate > 0 {
			m[money.NormalizeCurrency(row.Currency)] = rate
		}
	}
	m["TWD"] = 1
	return m, nil
}

// Lookup 依序採用使用者設定與內建的預設匯率，和 ToTWD 相同，但兩個都沒有時回傳 false，不當成 1。
func (m Map) Lookup(currency string) (float64, bool) {
	currency = money.NormalizeCurrency(currency)
	rate := m[currency]
	if rate <= 0 {
		rate = money.DefaultExchangeRates()[currency]
	}
	return rate, rate > 0 && !math.IsInf(rate, 0)
}

func stored(ctx context.Context, db dbq.DBTX, ownerID, currency string) (string, error) {
	text, err := dbq.New(db).RatesOne(ctx, dbq.RatesOneParams{UserID: ownerID, Currency: currency})
	if errors.Is(err, pgx.ErrNoRows) {
		return "", nil
	}
	return text, err
}

func fallback(currency string) float64 {
	if rate := money.DefaultExchangeRates()[currency]; rate > 0 {
		return rate
	}
	return 1
}

// ToTWD 對應 getExchangeRateToTwd。依序採用使用者設定、內建的預設匯率，都沒有時是 1。
func ToTWD(ctx context.Context, db dbq.DBTX, ownerID, currency string) (float64, error) {
	currency = money.NormalizeCurrency(currency)
	if currency == "TWD" {
		return 1, nil
	}
	text, err := stored(ctx, db, ownerID, currency)
	if err != nil {
		return 0, err
	}
	if rate := jsin.Number(text); rate > 0 {
		return rate, nil
	}
	return fallback(currency), nil
}

// text 對應 getExchangeRateToTwdAsDecimal。使用者設定的匯率原樣採用，不轉成浮點數。
func text(ctx context.Context, db dbq.DBTX, ownerID, currency string) (string, error) {
	value, err := stored(ctx, db, ownerID, currency)
	if err != nil {
		return "", err
	}
	if value = jsin.Trim(value); value != "" {
		return value, nil
	}
	d, err := new(apd.Decimal).SetFloat64(fallback(currency))
	if err != nil {
		return "", err
	}
	if d, err = money.RoundPlaces(d, 8); err != nil {
		return "", err
	}
	return money.Text(d), nil
}

// AtRate 對應 convertTwdAtRate：台幣除以匯率，四捨五入到小數第 2 位。匯率不大於 0 時原樣回傳。
func AtRate(twd, rate float64) float64 {
	if rate > 0 {
		return money.Round2(twd / rate)
	}
	return twd
}

// FromTWD 對應 convertFromTwd。m 有這個幣別時直接採用，不查資料庫，可以是 nil。
func FromTWD(ctx context.Context, db dbq.DBTX, ownerID string, twd float64, currency string, m Map) (float64, error) {
	currency = money.NormalizeCurrency(currency)
	if math.IsNaN(twd) {
		twd = 0
	}
	if currency == "TWD" {
		return twd, nil
	}
	rate := m[currency]
	if rate <= 0 {
		var err error
		if rate, err = ToTWD(ctx, db, ownerID, currency); err != nil {
			return 0, err
		}
	}
	return AtRate(twd, rate), nil
}

// InputError 是輸入的金額或匯率有問題，文字會直接回給使用者。各 API 自行決定狀態碼與其他欄位。
type InputError string

func (e InputError) Error() string { return string(e) }

const errRate = InputError("匯率必須為有限且大於 0 的數值")

// Conversion 對應 ConvertToTwdResult。FxRate 是最多 8 位小數的文字，要原樣存進資料庫。
type Conversion struct {
	Currency       string
	OriginalAmount float64
	FxRate         string
	TWD            float64 // 四捨五入到小數第 2 位
}

// Convert 對應 convertToTwd，把原幣金額換成台幣。
//
// rate 是使用者指定的匯率，空白代表沒有指定，改用資料庫的匯率。JSON 送來的值請先用
// jsin.String 轉成文字，null 與沒送都要傳空字串。輸入不合理時回傳 InputError。
func Convert(ctx context.Context, db dbq.DBTX, ownerID string, original float64, currency, rate string) (Conversion, error) {
	currency = money.NormalizeCurrency(currency)
	if math.IsInf(original, 0) || !(original > 0) {
		return Conversion{}, InputError("金額必須為有限且大於 0 的數值")
	}
	fx := "1"
	switch {
	case currency == "TWD":
	case jsin.Trim(rate) != "":
		d, err := positive(rate)
		if err != nil {
			return Conversion{}, err
		}
		if d, err = money.RoundPlaces(d, 8); err != nil {
			return Conversion{}, errRate
		}
		fx = money.Text(d)
	default:
		var err error
		if fx, err = text(ctx, db, ownerID, currency); err != nil {
			return Conversion{}, err
		}
	}
	d, err := positive(fx)
	if err != nil {
		return Conversion{}, err
	}
	amount, err := new(apd.Decimal).SetFloat64(original)
	if err != nil {
		return Conversion{}, err
	}
	var product apd.Decimal
	if _, err := money.Default.Mul(&product, amount, d); err != nil {
		return Conversion{}, InputError("換算後金額超出可接受範圍")
	}
	rounded, err := money.RoundPlaces(&product, 2)
	if err != nil {
		return Conversion{}, InputError("換算後金額超出可接受範圍")
	}
	twd, err := rounded.Float64()
	if err != nil {
		return Conversion{}, InputError("換算後金額超出可接受範圍")
	}
	return Conversion{currency, original, fx, twd}, nil
}

func positive(s string) (*apd.Decimal, error) {
	d, err := money.ParseDecimal(s)
	if err != nil {
		return nil, InputError(err.Error())
	}
	if d.Form != apd.Finite || d.Sign() <= 0 {
		return nil, errRate
	}
	return d, nil
}

// Settings 對應 ExchangeRateSettings。
type Settings struct {
	AutoUpdate   bool
	LastSyncedAt int64
}

// LoadSettings 對應 getExchangeRateSettings，還沒有設定時都是零值。
func LoadSettings(ctx context.Context, db dbq.DBTX, ownerID string) (Settings, error) {
	row, err := dbq.New(db).RatesSettings(ctx, ownerID)
	if errors.Is(err, pgx.ErrNoRows) {
		return Settings{}, nil
	}
	if err != nil {
		return Settings{}, err
	}
	var s Settings
	s.AutoUpdate = row.AutoUpdate != nil && *row.AutoUpdate != 0
	if row.LastSyncedAt != nil {
		s.LastSyncedAt = *row.LastSyncedAt
	}
	return s, nil
}
