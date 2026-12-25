package reports

import (
	"encoding/json/jsontext"
	"errors"
	"net/http"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
)

type handlers struct{ d *core.Deps }

// Register 登記 GET /api/reports，屬於 reports 群組。
func Register(rt *httpapi.Router, d *core.Deps) {
	rt.API("reports", "GET /api/reports", d.Access.User(handlers{d}.show))

	apitoken.BindLedger(rt, d, "GET /api/reports", handlers{d}.show, apitoken.ReportsRead, apitoken.TransactionsRead, apitoken.InvestmentsRead, apitoken.AccountsRead)
}

// CurrencyError 是基準幣別有問題時的回應。
type CurrencyError struct {
	Error        string `json:"error"`
	Code         string `json:"code"` // InvalidCurrency 或 RateUnavailable
	BaseCurrency string `json:"baseCurrency"`
}

// page 沒有要求基準幣別時不能多出 currency 與 availableCurrencies 兩個欄位。
type page struct {
	Summary
	Currency            *RateInfo      `json:"currency,omitzero"`
	AvailableCurrencies []string       `json:"availableCurrencies,omitzero"`
	InfoBoard           *InfoBoard     `json:"infoBoard,omitzero"`
	Comparison          jsontext.Value `json:"comparison,omitzero"` // 只有 compare=1 時才有
}

func (h handlers) show(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	query := r.URL.Query()
	raw := query.Get("baseCurrency")
	base, ok := ResolveBaseCurrency(raw)
	if !ok {
		return nil, httpapi.RejectBody(http.StatusBadRequest, CurrencyError{"不是有效的 ISO 4217 幣別代碼", "InvalidCurrency", raw})
	}
	var out page
	if query.Get("include") == "infoBoard" { // 可能對外連線，所以放在下面的交易以外
		b, err := LoadInfoBoard(r.Context(), h.d, id.ActorID)
		if err != nil {
			return nil, err
		}
		out.InfoBoard = &b
	}
	var currency *CurrencyContext
	var comparison *Comparison
	var previous Summary
	now, compare := h.d.Now(), query.Get("compare") == "1"
	err := h.d.Store.ReadSnapshot(r.Context(), func(tx pgx.Tx) error {
		var err error
		out.Summary, err = LoadSummary(r.Context(), tx, now, id.OwnerID, SummaryOptions{query.Get("type"), query.Get("from"), query.Get("to")}, id.Timezone)
		if err == nil && compare {
			comparison, previous, err = loadComparison(r.Context(), tx, now, id.OwnerID, query.Get("type"), out.Summary, id.Timezone)
		}
		if err != nil || !query.Has("baseCurrency") {
			return err
		}
		currency, err = LoadCurrencyContext(r.Context(), h.d, tx, id.OwnerID, base)
		return err
	})
	if errors.Is(err, ErrInvalidDateRange) {
		return nil, httpapi.Reject(http.StatusBadRequest, err.Error())
	}
	if err != nil {
		return nil, err
	}
	if query.Has("baseCurrency") {
		if currency == nil {
			return nil, httpapi.RejectBody(http.StatusBadRequest, CurrencyError{"無法取得 " + base + " 匯率，請先於匯率設定新增", "RateUnavailable", base})
		}
		if out.Summary, err = ConvertSummary(out.Summary, currency.Rate.RateToBase, base); err != nil {
			return nil, err
		}
		if previous, err = ConvertSummary(previous, currency.Rate.RateToBase, base); err != nil {
			return nil, err
		}
		out.Currency, out.AvailableCurrencies = &currency.Rate, currency.AvailableCurrencies
	}
	if compare {
		if out.Comparison, err = comparison.value(previous); err != nil {
			return nil, err
		}
	}
	return httpapi.JSON(http.StatusOK, out)
}
