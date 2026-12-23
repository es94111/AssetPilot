package quoteapi

import (
	"cmp"
	"context"
	"errors"
	"math"
	"net/http"
	"slices"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/quotes"
	"github.com/es94111/AssetPilot/server/internal/stocks"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/textx"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

type batchResult struct {
	StockID      string  `json:"stockId"`
	Symbol       string  `json:"symbol"`
	Market       string  `json:"market,omitzero"` // 只有美股有
	Status       string  `json:"status"`
	CurrentPrice float64 `json:"currentPrice,omitzero"`
	PriceSource  string  `json:"priceSource,omitzero"`
	PriceType    string  `json:"priceType,omitzero"`
	FetchedAt    string  `json:"fetchedAt,omitzero"`
	Error        string  `json:"error,omitzero"`
}

// batchFetch 只查價，不寫入。寫入由網頁確認後另外呼叫 batch-price。
func (h handlers) batchFetch(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body := jsin.Read(r.Body, maxBody)
	arg := dbq.QuotesHoldingsParams{UserID: id.OwnerID, Ids: []string{}}
	items, _ := body["stockIds"].([]any)
	for _, v := range items {
		if text := idText(v); text != "" && len(arg.Ids) < 500 {
			arg.Ids = append(arg.Ids, text)
		}
	}
	if jsin.Truthy(body["market"]) {
		arg.Market = stocks.NormalizeMarket(jsin.String(body["market"]))
	}
	rows, err := dbq.New(h.d.Store.Pool).QuotesHoldings(r.Context(), arg)
	if err != nil {
		return nil, err
	}
	results := make([]batchResult, 0, len(rows))
	for _, f := range quotes.FetchAll(r.Context(), rows, quotes.DefaultLimit, h.fetchHolding) {
		if f.Err != nil { // Node 在這個分支沒有 market
			f.Value = batchResult{StockID: f.Item.ID, Symbol: f.Item.Symbol, Status: "failed", Error: f.Err.Error()}
		}
		results = append(results, f.Value)
	}
	return httpapi.JSON(http.StatusOK, map[string]any{"results": results})
}

// idText 對應 String(v)。null 會變成文字 "null"，不能略過：清單裡只有它時，
// 略過會變成沒有指定股票而查詢全部持股。
func idText(v any) string {
	switch v {
	case nil:
		return "null"
	case false:
		return "false"
	case 0.0:
		return "0"
	}
	switch v.(type) {
	case string, bool, float64:
		return jsin.String(v)
	}
	return "[object Object]"
}

func (h handlers) fetchHolding(ctx context.Context, s dbq.QuotesHoldingsRow) (batchResult, error) {
	out := batchResult{StockID: s.ID, Symbol: s.Symbol, Status: "failed", Error: "查詢失敗"}
	price, source, kind := 0.0, "", ""
	if s.Market != nil && stocks.NormalizeMarket(*s.Market) == stocks.US {
		out.Market = stocks.US
		q, err := h.quotes.USQuote(ctx, s.Symbol)
		if err != nil {
			return out, err
		}
		price, source, kind = q.Price, q.Source, q.Type
	} else if q := h.quotes.Taiwan(ctx, s.Symbol); q != nil {
		price, source, kind = q.Price, q.Source, q.Type
	}
	if price > 0 {
		out.Status, out.Error, out.CurrentPrice, out.PriceSource, out.PriceType = "ok", "", price, source, kind
		out.FetchedAt = usertime.ISO(h.d.Now())
	}
	return out, nil
}

type priceUpdate struct {
	id       string
	price    float64
	hasPrice bool // 沒有送股價時沿用原本的
	invalid  bool
	delisted int64 // -1 代表不改
}

// readUpdates 對應 body.updates，或舊版 App 送的 body.prices。兩種都沒有時 ok 為 false。
func readUpdates(body jsin.Body) (updates []priceUpdate, broken, ok bool) {
	items, isUpdates := body["updates"].([]any)
	legacy := false
	if !isUpdates {
		if items, legacy = body["prices"].([]any); !legacy {
			return nil, false, false
		}
		if slices.Contains(items, nil) {
			return nil, true, true // Node 在轉換整份清單時就會失敗，一筆都不會寫入
		}
	}
	for _, item := range items {
		if item == nil {
			return updates, true, true
		}
		fields, _ := item.(map[string]any)
		id := fields["stockId"]
		if !jsin.Truthy(id) {
			id = fields["id"]
		}
		if !jsin.Truthy(id) {
			continue
		}
		u := priceUpdate{id: idText(id), delisted: -1}
		if v := fields["currentPrice"]; v != nil && v != "" {
			u.price, u.hasPrice = jsin.Number(v), true
			u.invalid = math.IsNaN(u.price) || math.IsInf(u.price, 0) || u.price < 0
		}
		if v, isBool := fields["delisted"].(bool); isBool && !legacy {
			u.delisted = 0
			if v {
				u.delisted = 1
			}
		}
		updates = append(updates, u)
	}
	return updates, false, true
}

// batchPrice 寫入多檔股票的現價。
//
// Node 逐筆寫入，遇到不合理的股價才回 400，前面的已經存好。這裡刻意保留相同的結果：
// 有問題的那筆之前照常寫入，之後的不處理。
func (h handlers) batchPrice(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	updates, broken, ok := readUpdates(jsin.Read(r.Body, maxBody))
	if !ok {
		return nil, httpapi.Reject(http.StatusBadRequest, "無效資料")
	}
	ctx, now := r.Context(), h.d.NowMS()
	updated, invalid := 0, false
	if err := h.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		updated, invalid = 0, false // 交易重跑時從頭計算
		if len(updates) == 0 {
			return nil
		}
		if err := store.LockOwner(ctx, tx, "stocks", id.OwnerID); err != nil {
			return err
		}
		ids := make([]string, len(updates))
		for i, u := range updates {
			ids[i] = u.id
		}
		q := dbq.New(tx)
		rows, err := q.QuotesLockPrices(ctx, dbq.QuotesLockPricesParams{UserID: id.OwnerID, Ids: ids})
		if err != nil {
			return err
		}
		arg := dbq.QuotesSetPricesParams{UserID: id.OwnerID, UpdatedAt: &now, Ids: []string{}, Prices: []float64{}, Delisted: []int64{}}
		current := map[string]float64{}
		for _, row := range rows {
			current[row.ID] = 0
			if row.CurrentPrice != nil {
				current[row.ID] = *row.CurrentPrice
			}
		}
		at := map[string]int{} // 同一檔股票出現多次時，以最後一次為準
		for _, u := range updates {
			price, exists := current[u.id]
			if !exists {
				continue
			}
			if u.invalid {
				invalid = true
				break
			}
			if u.hasPrice {
				price = u.price
				current[u.id] = price
			}
			i, seen := at[u.id]
			if !seen {
				i = len(arg.Ids)
				at[u.id] = i
				arg.Ids, arg.Prices, arg.Delisted = append(arg.Ids, u.id), append(arg.Prices, price), append(arg.Delisted, -1)
			}
			arg.Prices[i] = price
			if u.delisted >= 0 {
				arg.Delisted[i] = u.delisted
			}
			updated++
		}
		return q.QuotesSetPrices(ctx, arg)
	}); err != nil {
		return nil, err
	}
	if invalid {
		return nil, httpapi.Reject(http.StatusBadRequest, "股價必須為大於或等於 0 的數字")
	}
	if broken {
		return nil, errors.New("股價清單含有 null") // Node 在這裡會丟出 TypeError
	}
	return httpapi.JSON(http.StatusOK, map[string]any{"ok": true, "updated": updated})
}

type tradeBody struct {
	ID     string  `json:"id"`
	Date   string  `json:"date"`
	Type   string  `json:"type"`
	Shares float64 `json:"shares"`
	Price  float64 `json:"price"`
}

type historyBody struct {
	Symbol       string          `json:"symbol"`
	Name         string          `json:"name"`
	Market       string          `json:"market"`
	From         string          `json:"from"`
	To           string          `json:"to"`
	Candles      []quotes.Candle `json:"candles"`
	Transactions []tradeBody     `json:"transactions"`
}

func (h handlers) history(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ctx, db := r.Context(), dbq.New(h.d.Store.Pool)
	stock, err := db.QuotesStock(ctx, dbq.QuotesStockParams{ID: r.PathValue("id"), UserID: id.OwnerID})
	if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		return nil, err
	}
	symbol := jsin.Trim(stock.Symbol)
	if symbol == "" {
		return nil, httpapi.Reject(http.StatusNotFound, "股票不存在")
	}
	if stock.Market != nil && textx.Upper(cmp.Or(*stock.Market, stocks.TW)) != stocks.TW {
		return nil, httpapi.Reject(http.StatusBadRequest, "目前僅支援台股歷史 K 線資料")
	}
	params, today := query(r), h.d.Now().UTC()
	from := cmp.Or(params.Get("from"), today.AddDate(-1, 0, 0).Format(time.DateOnly))
	to := cmp.Or(params.Get("to"), today.Format(time.DateOnly))
	if !usertime.ValidDate(from) || !usertime.ValidDate(to) || from > to {
		return nil, httpapi.Reject(http.StatusBadRequest, "日期格式錯誤，請使用 YYYY-MM-DD")
	}
	if months(to)-months(from) > 60 {
		return nil, httpapi.Reject(http.StatusBadRequest, "查詢區間不可超過 5 年")
	}
	body := historyBody{Symbol: symbol, Name: cmp.Or(stock.Name, symbol), Market: stocks.TW, From: from, To: to}
	if body.Candles, err = h.quotes.History(ctx, symbol, from, to); err == nil {
		var rows []dbq.QuotesTradesRow
		rows, err = db.QuotesTrades(ctx, dbq.QuotesTradesParams{StockID: stock.ID, UserID: id.OwnerID, FromDate: from, ToDate: to})
		for _, row := range rows {
			body.Transactions = append(body.Transactions, tradeBody(row))
		}
	}
	if err != nil {
		h.d.Log.Error("歷史股價查詢失敗", "err", err)
		return nil, httpapi.Reject(http.StatusServiceUnavailable, "歷史股價暫時無法取得，請稍後再試")
	}
	return httpapi.JSON(http.StatusOK, body)
}

// months 把 YYYY-MM-DD 換成從西元 0 年起的月數。
func months(date string) int {
	at, _ := time.Parse(time.DateOnly, date) // 已經檢查過格式
	return at.Year()*12 + int(at.Month())
}
