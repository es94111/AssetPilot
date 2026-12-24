package reports

import (
	"context"
	"slices"

	"github.com/cockroachdb/apd/v3"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/rates"
	"github.com/es94111/AssetPilot/server/internal/textx"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

const twd = "TWD"

// 匯率來源，對應 ReportRateSource。
const (
	SourceIdentity = "identity"         // 基準幣別就是台幣，不必換算
	SourceManual   = "manual"           // 使用者手動輸入
	SourceAPI      = "exchangerate-api" // 匯率服務，包含沿用快取
	SourceDefault  = "default"          // 內建的預設匯率
)

// RateSourceLabel 對應 reportRateSourceLabel，是 CSV 匯出使用的中文說明。不認得的來源原樣回傳。
func RateSourceLabel(source string) string {
	switch source {
	case SourceIdentity:
		return "基準幣別為 TWD，無須換算"
	case SourceManual:
		return "手動輸入匯率"
	case SourceAPI:
		return "全球即時匯率 API（沿用既有快取）"
	case SourceDefault:
		return "系統預設匯率（尚未設定該幣別）"
	}
	return source
}

// ResolveBaseCurrency 對應 resolveReportBaseCurrency。沒有指定或空白時是 TWD。
// 不是有效的 ISO 4217 代碼時回傳 false，由呼叫端回 400。
func ResolveBaseCurrency(raw string) (string, bool) {
	code := textx.Upper(textx.Trim(raw))
	if code == "" {
		return twd, true
	}
	if !money.ValidCurrency(code) {
		return "", false
	}
	return code, true
}

// RateInfo 對應 ReportRateInfo，是報表回應的 currency 欄位。
type RateInfo struct {
	BaseCurrency string  `json:"baseCurrency"`
	RateToBase   string  `json:"rateToBase"` // 1 單位基準幣別等於多少台幣
	Source       string  `json:"source"`
	FetchedAt    *string `json:"fetchedAt"` // 沒有取得時間的來源（台幣、內建匯率）是 null
}

// CurrencyContext 對應 ReportCurrencyContext。
type CurrencyContext struct {
	Rate                RateInfo `json:"rate"`
	AvailableCurrencies []string `json:"availableCurrencies"`
}

// LoadCurrencyContext 對應 getReportCurrencyContext，不會對外連線。
//
// 依序採用使用者手動輸入的匯率、30 分鐘內的共用快取與使用者同步的匯率中較新的一個、內建匯率。
// 都沒有時回傳 nil，呼叫端回 400 RateUnavailable。base 先用 ResolveBaseCurrency 檢查過。
func LoadCurrencyContext(ctx context.Context, d *core.Deps, db dbq.DBTX, userID, base string) (*CurrencyContext, error) {
	rows, err := dbq.New(db).ReportsExchangeRates(ctx, userID)
	if err != nil {
		return nil, err
	}
	return currencyContext(rows, base, rates.From(d).Snapshot(), d.NowMS()), nil
}

// currencyContext 對應 buildReportCurrencyContext。
func currencyContext(rows []dbq.ReportsExchangeRatesRow, base string, cached map[string]rates.Cached, now int64) *CurrencyContext {
	base = money.NormalizeCurrency(base)
	rate, source, updatedAt := resolveRate(base, rows, cached, now)
	if rate == nil {
		return nil
	}
	info := RateInfo{BaseCurrency: base, RateToBase: money.Text(rate), Source: source}
	if updatedAt > 0 {
		info.FetchedAt = new(usertime.ISOMillis(updatedAt))
	}
	return &CurrencyContext{info, availableCurrencies(rows, cached, now)}
}

// resolveRate 對應 resolveRateToTwdFromRows。沒有可用的匯率時第一個值是 nil。
func resolveRate(target string, rows []dbq.ReportsExchangeRatesRow, cached map[string]rates.Cached, now int64) (*apd.Decimal, string, int64) {
	if target == twd {
		return apd.New(1, 0), SourceIdentity, 0
	}
	if !money.ValidCurrency(target) {
		return nil, "", 0
	}
	var own *apd.Decimal
	var updatedAt int64
	i := slices.IndexFunc(rows, func(r dbq.ReportsExchangeRatesRow) bool { return money.NormalizeCurrency(r.Currency) == target })
	if i >= 0 {
		row := rows[i]
		own = usableRate(row.RateToTwd)
		if row.UpdatedAt != nil {
			updatedAt = *row.UpdatedAt
		}
		if own != nil && row.IsManual != nil && *row.IsManual != 0 {
			return own, SourceManual, updatedAt
		}
	}
	c, ok := cached[target]
	if shared := usableRate(c.Rate); ok && recent(c, now) && shared != nil && (own == nil || c.FetchedAt > updatedAt) {
		return shared, SourceAPI, c.FetchedAt
	}
	if own != nil {
		return own, SourceAPI, updatedAt
	}
	return usableRate(money.DefaultExchangeRates()[target]), SourceDefault, 0
}

func recent(c rates.Cached, now int64) bool {
	age := now - c.FetchedAt
	return age >= 0 && age < rates.CacheTTL.Milliseconds()
}

// usableRate 對應 isUsableReportRate，不能使用的匯率回傳 nil。
func usableRate(v any) *apd.Decimal {
	if d := Decimal(v); d.Sign() > 0 {
		return d
	}
	return nil
}

// availableCurrencies 對應 availableCurrenciesFromRows。
func availableCurrencies(rows []dbq.ReportsExchangeRatesRow, cached map[string]rates.Cached, now int64) []string {
	codes := []string{twd}
	add := func(code string) {
		if code = money.NormalizeCurrency(code); money.ValidCurrency(code) {
			codes = append(codes, code)
		}
	}
	for _, row := range rows {
		if usableRate(row.RateToTwd) != nil {
			add(row.Currency)
		}
	}
	for code := range money.DefaultExchangeRates() {
		add(code)
	}
	for code, c := range cached {
		if recent(c, now) && usableRate(c.Rate) != nil {
			add(code)
		}
	}
	slices.Sort(codes)
	return slices.Compact(codes)
}
