package stocks

import (
	"cmp"
	"encoding/json/jsontext"
	"fmt"
	"math"
	"net/http"
	"regexp"
	"slices"
	"strconv"
	"strings"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/rates"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

type tradeHandlers struct{ d *core.Deps }

// RegisterTrades 登記股票交易與已實現損益，群組名稱 stocks。
func RegisterTrades(rt *httpapi.Router, d *core.Deps) {
	h := tradeHandlers{d}
	rt.API("stocks", "GET /api/stock-transactions", d.Access.User(h.list))
	rt.API("stocks", "POST /api/stock-transactions", d.Access.LedgerWrite(h.create))
	rt.API("stocks", "PUT /api/stock-transactions/{id}", d.Access.LedgerWrite(h.update))
	rt.API("stocks", "DELETE /api/stock-transactions/{id}", d.Access.LedgerWrite(h.remove))
	rt.API("stocks", "POST /api/stock-transactions/batch-delete", d.Access.LedgerWrite(h.removeBatch))
	rt.API("stocks", "GET /api/stock-realized", d.Access.User(h.realized))
	rt.API("stocks", "GET /api/stock-realized-pl", d.Access.User(h.realizedPL))

	apitoken.BindLedger(rt, d, "GET /api/stock-transactions", h.list, apitoken.InvestmentsRead)
	apitoken.BindLedger(rt, d, "POST /api/stock-transactions", h.create, apitoken.InvestmentsWrite)
	apitoken.BindLedger(rt, d, "PUT /api/stock-transactions/{id}", h.update, apitoken.InvestmentsWrite)
	apitoken.BindLedger(rt, d, "DELETE /api/stock-transactions/{id}", h.remove, apitoken.InvestmentsWrite)
	apitoken.BindLedger(rt, d, "POST /api/stock-transactions/batch-delete", h.removeBatch, apitoken.BatchWrite, apitoken.InvestmentsWrite)
	apitoken.BindLedger(rt, d, "GET /api/stock-realized", h.realized, apitoken.InvestmentsRead)
	apitoken.BindLedger(rt, d, "GET /api/stock-realized-pl", h.realizedPL, apitoken.InvestmentsRead)
}

// 欄位名稱只能從這裡選，不把使用者輸入放進 SQL。
var tradeSorts = map[string]string{
	"date": "st.date", "type": "st.type", "symbol": "s.symbol", "shares": "st.shares",
	"price": "st.price", "fee": "st.fee", "tax": "st.tax", "subtotal": "(st.shares * st.price)",
}

type tradePage struct {
	Data       []map[string]any `json:"data"`
	Total      int64            `json:"total"`
	Page       int64            `json:"page"`
	TotalPages int64            `json:"totalPages"`
}

func (h tradeHandlers) list(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	query := r.URL.Query()
	where, args := "WHERE st.user_id = $1", []any{id.OwnerID}
	filter := func(condition, value string) {
		args = append(args, value)
		where += fmt.Sprintf(" AND %s $%d", condition, len(args))
	}
	if v := query.Get("stockId"); v != "" {
		filter("st.stock_id =", v)
	}
	// 看不懂的日期會變成空字串：dateFrom 等於不篩選，dateTo 則查不到任何資料。和 Node 相同。
	if v := query.Get("dateFrom"); v != "" {
		filter("st.date >=", usertime.NormalizeDate(v))
	}
	if v := query.Get("dateTo"); v != "" {
		filter("st.date <=", usertime.NormalizeDate(v))
	}
	direction := "DESC"
	if query.Get("sortDir") == "asc" {
		direction = "ASC"
	}
	// nosemgrep: go.lang.security.injection.tainted-sql-string.tainted-sql-string -- 排序欄位來自固定清單，條件的值都用參數傳入
	sql := `SELECT st.*, s.symbol, s.name AS stock_name, s.market, s.currency
		FROM stock_transactions st LEFT JOIN stocks s ON st.stock_id = s.id AND s.user_id = st.user_id ` + where +
		" ORDER BY " + cmp.Or(tradeSorts[query.Get("sortBy")], "st.date") + " " + direction + ", st.created_at DESC, st.id DESC" // 最後用 id 決定順序，換頁時才不會重複或漏掉

	collect := func(sql string, args ...any) ([]map[string]any, error) {
		rows, err := h.d.Store.Pool.Query(r.Context(), sql, args...)
		if err != nil {
			return nil, err
		}
		return pgx.CollectRows(rows, store.RowMap)
	}
	if query.Get("page") == "" || query.Get("pageSize") == "" {
		rows, err := collect(sql, args...)
		if err != nil {
			return nil, err
		}
		return httpapi.JSON(http.StatusOK, rows)
	}
	page, err := pageNumber(query.Get("page"), math.MaxInt64/9999)
	if err != nil {
		return nil, err
	}
	size, err := pageNumber(query.Get("pageSize"), 9999)
	if err != nil {
		return nil, err
	}
	out := tradePage{Page: page}
	if err := h.d.Store.Pool.QueryRow(r.Context(), "SELECT count(*) FROM stock_transactions st "+where, args...).Scan(&out.Total); err != nil {
		return nil, err
	}
	out.TotalPages = (out.Total + size - 1) / size
	sql += fmt.Sprintf(" LIMIT $%d OFFSET $%d", len(args)+1, len(args)+2)
	if out.Data, err = collect(sql, append(args, size, (page-1)*size)...); err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, out)
}

var leadingInteger = regexp.MustCompile(`^[+-]?\d+`)

// pageNumber 對應 Math.max(1, Math.min(limit, parseInt(value)))。
// 不是數字開頭時 Node 會把 NaN 送進資料庫而得到 500，這裡也回傳錯誤。
func pageNumber(value string, limit int64) (int64, error) {
	digits := leadingInteger.FindString(jsin.Trim(value))
	if digits == "" {
		return 0, fmt.Errorf("分頁參數 %q 不是數字", value)
	}
	n, err := strconv.ParseInt(digits, 10, 64)
	if err != nil && !strings.HasPrefix(digits, "-") {
		n = limit // 超過 64 位元
	}
	return max(1, min(limit, n)), nil
}

// realizedRow 的數字用 JSNumber 輸出，資料庫裡的 NaN 才會和 Node 一樣是 null。
type realizedRow struct {
	ID            string         `json:"id"`
	Date          string         `json:"date"`
	StockID       string         `json:"stockId"`
	Market        string         `json:"market"`
	Currency      string         `json:"currency"`
	Symbol        string         `json:"symbol"`
	Name          string         `json:"name"`
	Shares        jsontext.Value `json:"shares"`
	SellPrice     jsontext.Value `json:"sellPrice"`
	Fee           jsontext.Value `json:"fee"`
	Tax           jsontext.Value `json:"tax"`
	SellRevenue   jsontext.Value `json:"sellRevenue"`
	CostPerShare  jsontext.Value `json:"costPerShare"`
	TotalCost     jsontext.Value `json:"totalCost"`
	RealizedPL    jsontext.Value `json:"realizedPL"`
	ReturnRate    jsontext.Value `json:"returnRate"`
	RealizedPLTWD jsontext.Value `json:"realizedPLTwd"`
}

func (h tradeHandlers) realized(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ctx, db := r.Context(), h.d.Store.Pool
	holdings, err := loadHoldings(ctx, db, id.OwnerID, r.URL.Query().Get("stockId"))
	if err != nil {
		return nil, err
	}
	fx := map[string]float64{}
	out := []realizedRow{}
	for _, held := range holdings {
		currency := Currency(value(held.Market))
		if _, ok := fx[currency]; !ok {
			if fx[currency], err = rates.ToTWD(ctx, db, id.OwnerID, currency); err != nil {
				return nil, err
			}
		}
		rows, err := held.legacySales(currency, fx[currency])
		if err != nil {
			return nil, err
		}
		out = append(out, rows...)
	}
	slices.SortStableFunc(out, func(a, b realizedRow) int { return strings.Compare(b.Date, a.Date) })
	return httpapi.JSON(http.StatusOK, out)
}

// legacySales 對應 app/api/stock-realized/route.ts，計算和 LoadRealized 相同，只是欄位不同。
func (h holding) legacySales(currency string, fx float64) ([]realizedRow, error) {
	sales, err := h.sales()
	if err != nil {
		return nil, err
	}
	out := make([]realizedRow, len(sales))
	n := store.JSNumber
	for i, s := range sales {
		t := s.trade
		var c calc
		gainTWD := c.mul(s.RealizedPL, decimal(fx))
		if c.err != nil {
			return nil, c.err
		}
		out[i] = realizedRow{
			ID: t.ID, Date: t.Date, StockID: h.ID, Market: NormalizeMarket(value(h.Market)), Currency: currency, Symbol: h.Symbol, Name: h.Name,
			Shares: n(t.Shares), SellPrice: n(t.Price), Fee: n(finite(value(t.Fee))), Tax: n(finite(value(t.Tax))),
			SellRevenue: n(roundMoney(s.SellRevenue, currency)), CostPerShare: n(RoundPlaces(s.CostPerShare, 2)),
			TotalCost: n(roundMoney(s.TotalCost, currency)), RealizedPL: n(roundMoney(s.RealizedPL, currency)),
			ReturnRate: n(RoundPlaces(s.ReturnRate, 2)), RealizedPLTWD: n(RoundPlaces(gainTWD, 0)),
		}
	}
	return out, nil
}

func (h tradeHandlers) realizedPL(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	report, err := LoadRealized(r.Context(), h.d.Store.Pool, h.d.Now(), id.OwnerID, RealizedOptions{})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, report)
}
