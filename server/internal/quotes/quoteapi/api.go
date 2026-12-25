// Package quoteapi 是股票搜尋、報價、批次報價、歷史股價的 API，以及股價的自動更新。
// 抓取與快取在 quotes，這裡加上市場規則與資料庫。
package quoteapi

import (
	"context"
	"net/http"
	"net/url"
	"regexp"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/quotes"
	"github.com/es94111/AssetPilot/server/internal/stocks"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

const maxBody = 10 << 20

type handlers struct {
	d      *core.Deps
	quotes *quotes.Service
}

// Register 登記股票查詢的 API，群組名稱 stocks。
func Register(rt *httpapi.Router, d *core.Deps) {
	h := handlers{d, quotes.From(d)}
	rt.API("stocks", "GET /api/twse/search", d.Access.User(h.search))
	rt.API("stocks", "GET /api/twse/stock/{symbol}", d.Access.User(h.twseStock))
	rt.API("stocks", "GET /api/stocks/quote", d.Access.User(h.quote))
	rt.API("stocks", "POST /api/stocks/batch-fetch", d.Access.LedgerWrite(h.batchFetch))
	rt.API("stocks", "POST /api/stocks/batch-price", d.Access.LedgerWrite(h.batchPrice))
	rt.API("stocks", "GET /api/stocks/{id}/history", d.Access.User(h.history))

	apitoken.BindLedger(rt, d, "POST /api/stocks/batch-fetch", h.batchFetch, apitoken.BatchWrite, apitoken.InvestmentsRead)
	apitoken.BindLedger(rt, d, "GET /api/stocks/quote", h.quote, apitoken.InvestmentsRead)
	apitoken.BindLedger(rt, d, "GET /api/stocks/{id}/history", h.history, apitoken.InvestmentsRead)
	apitoken.BindLedger(rt, d, "POST /api/stocks/batch-price", h.batchPrice, apitoken.BatchWrite, apitoken.InvestmentsWrite)
}

// RegisterAdmin 登記管理員手動更新股價，群組名稱 admin。
func RegisterAdmin(rt *httpapi.Router, d *core.Deps) {
	rt.API("admin", "POST /api/admin/stock-price-update/run-now", d.Access.Admin(
		func(r *http.Request, _ auth.Identity) (*httpapi.Response, error) {
			// 管理員離開頁面後仍要做完並寫下結果，和 Node 相同。
			return httpapi.JSON(http.StatusOK, Prices(d).Run(context.WithoutCancel(r.Context()), "管理員手動"))
		}))
}

var strayPercent = regexp.MustCompile(`%[0-9A-Fa-f]{2}|%`)

// query 對應 new URL(request.url).searchParams。標準庫會丟掉含有分號或錯誤 % 編碼的參數，
// 先補成正確的編碼，才會和 Node 一樣讀到原文。
func query(r *http.Request) url.Values {
	raw := strayPercent.ReplaceAllStringFunc(strings.ReplaceAll(r.URL.RawQuery, ";", "%3B"), func(s string) string {
		if s == "%" {
			return "%25"
		}
		return s
	})
	values, _ := url.ParseQuery(raw)
	return values
}

func (h handlers) search(r *http.Request, _ auth.Identity) (*httpapi.Response, error) {
	q := textx.Trim(query(r).Get("q"))
	if q == "" {
		return httpapi.JSON(http.StatusOK, []any{})
	}
	if textx.Len(q) > 20 {
		return nil, httpapi.Reject(http.StatusBadRequest, "查詢字串過長")
	}
	results := []map[string]any{}
	rows := h.quotes.List(r.Context())
	for i := range rows {
		l := &rows[i]
		found, ok := contains(l.Code, q)
		if ok && !found {
			found, ok = contains(l.Name, q)
		}
		if !ok { // Node 對缺少的欄位呼叫 includes 會失敗
			return httpapi.JSON(http.StatusInternalServerError, map[string]any{
				"error": "搜尋失敗：Cannot read properties of undefined (reading 'includes')",
			})
		}
		if !found {
			continue
		}
		item := map[string]any{"symbol": l.Code, "closingPrice": l.Price()}
		if l.Name != nil {
			item["name"] = l.Name
		}
		// Node 會先看完整份清單才取前 10 筆，所以後面的資料有問題時一樣會失敗。
		if len(results) < 10 {
			results = append(results, item)
		}
	}
	return httpapi.JSON(http.StatusOK, results)
}

// contains 對應 v.includes(q)，v 不是文字時 ok 為 false。
func contains(v any, q string) (found, ok bool) {
	s, ok := v.(string)
	return strings.Contains(s, q), ok
}

var (
	twseSymbol = regexp.MustCompile(`^[A-Za-z0-9]{2,10}$`) // 不用 (?i)，它會多收 ſ 和 K 之類的字元
	notDigit   = regexp.MustCompile(`\D`)
)

func (h handlers) twseStock(r *http.Request, _ auth.Identity) (*httpapi.Response, error) {
	symbol := textx.Trim(r.PathValue("symbol"))
	if symbol == "" {
		return nil, httpapi.Reject(http.StatusBadRequest, "請輸入股票代號")
	}
	if !twseSymbol.MatchString(symbol) {
		return nil, httpapi.Reject(http.StatusBadRequest, "股票代號格式不正確")
	}
	ctx, params := r.Context(), query(r)
	if params.Get("realtime") == "1" {
		if q := h.quotes.Realtime(ctx, symbol); q != nil && q.Price > 0 {
			return httpapi.JSON(http.StatusOK, q.JSON())
		}
	}
	if day := notDigit.ReplaceAllString(params.Get("date"), ""); len(day) == 8 {
		if q := h.quotes.TWSEStockDay(ctx, symbol, day); q != nil && q.Price > 0 {
			return httpapi.JSON(http.StatusOK, q.JSON())
		}
		if q := h.quotes.TPExStockDay(ctx, symbol, day); q != nil && q.Price > 0 {
			return httpapi.JSON(http.StatusOK, q.JSON())
		}
	}
	if l := quotes.Find(h.quotes.List(ctx), symbol); l != nil {
		return httpapi.JSON(http.StatusOK, l.JSON())
	}
	return httpapi.JSON(http.StatusOK, map[string]any{"found": false})
}

type quoteBody struct {
	Status       string  `json:"status"`
	Market       string  `json:"market"`
	Currency     string  `json:"currency"`
	Symbol       string  `json:"symbol"`
	Name         string  `json:"name"`
	StockType    string  `json:"stockType"`
	CurrentPrice float64 `json:"currentPrice"`
	PriceSource  string  `json:"priceSource"`
	PriceType    string  `json:"priceType"`
	DataDate     string  `json:"dataDate"`
	DataTime     string  `json:"dataTime"`
}

func notFound(message string) (*httpapi.Response, error) {
	return httpapi.JSON(http.StatusOK, map[string]any{"status": "not_found", "error": message})
}

func (h handlers) quote(r *http.Request, _ auth.Identity) (*httpapi.Response, error) {
	params := query(r)
	market := stocks.NormalizeMarket(params.Get("market"))
	symbol := stocks.NormalizeSymbol(params.Get("symbol"), market)
	if !stocks.ValidSymbol(symbol, market) {
		return nil, httpapi.RejectBody(http.StatusBadRequest, map[string]any{"status": "invalid", "error": "股票代號格式不正確"})
	}
	body := quoteBody{Status: "ok", Market: market, Currency: stocks.Currency(market), Symbol: symbol, Name: symbol, StockType: "stock"}
	if market == stocks.US {
		return h.usQuote(r.Context(), body)
	}
	if q := h.quotes.Taiwan(r.Context(), symbol); q != nil {
		if q.Name != "" {
			body.Name = q.Name
		}
		body.CurrentPrice, body.PriceSource, body.PriceType = q.Price, q.Source, q.Type
		body.DataDate, body.DataTime = q.Date, q.Time
		return httpapi.JSON(http.StatusOK, body)
	}
	if l := quotes.Find(h.quotes.List(r.Context()), symbol); l != nil && l.Price() > 0 {
		if name := jsin.String(l.Name); name != "" {
			body.Name = name
		}
		body.CurrentPrice, body.PriceSource, body.PriceType = l.Price(), "close", l.Type()
		return httpapi.JSON(http.StatusOK, body)
	}
	return notFound("找不到此股票代號")
}

func (h handlers) usQuote(ctx context.Context, body quoteBody) (*httpapi.Response, error) {
	// 名稱與種類只是補充，查不到仍照常回應。兩個查詢同時進行。
	info := make(chan *quotes.USInfo, 1)
	go func() {
		found, _ := h.quotes.USInfo(ctx, body.Symbol)
		info <- found
	}()
	q, err := h.quotes.USQuote(ctx, body.Symbol)
	if err != nil {
		return httpapi.JSON(http.StatusServiceUnavailable, map[string]any{
			"status": "service_unavailable", "error": "股價服務暫時無法回應：" + err.Error(),
		})
	}
	extra := <-info
	if q.Price <= 0 {
		return notFound("找不到此美股代號")
	}
	if q.Name != "" {
		body.Name = q.Name
	}
	if extra != nil {
		body.StockType = extra.StockType
		if extra.Name != "" {
			body.Name = extra.Name
		}
	}
	body.CurrentPrice, body.PriceSource, body.PriceType, body.DataDate, body.DataTime = q.Price, q.Source, q.Type, q.Date, q.Time
	return httpapi.JSON(http.StatusOK, body)
}
