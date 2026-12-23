package stockapi

import (
	"cmp"
	"errors"
	"math"
	"net/http"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/quotes"
	"github.com/es94111/AssetPilot/server/internal/stocks"
)

const noStock = "股票不存在"

// stockType 是請求指定的類型，看不懂時是空字串。
func stockType(body jsin.Body) string {
	switch kind, _ := body["stockType"].(string); kind {
	case "stock", "etf", "warrant":
		return kind
	}
	return ""
}

func (h handlers) create(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body := jsin.Read(r.Body, maxBody)
	market := stocks.NormalizeMarket(text(body["market"]))
	symbol := stocks.NormalizeSymbol(text(body["symbol"]), market)
	switch {
	case symbol == "":
		return nil, badRequest("股票代號為必填")
	case stocks.ValidSymbol(symbol, market):
	case market == stocks.US:
		return nil, badRequest("美股代號格式不正確")
	default:
		return nil, badRequest("台股代號格式不正確（限 1-8 字 ASCII 數字 / 字母）")
	}
	kind := stockType(body)
	if kind == "" && market == stocks.TW {
		kind = quotes.InferStockType(symbol)
	}
	kind = cmp.Or(kind, "stock")
	name := cmp.Or(jsin.Trim(text(body["name"])), "（未命名）")
	stockID, currency := ids.New(), stocks.Currency(market)
	err := h.locked(r.Context(), id, func(_ pgx.Tx, q *dbq.Queries) error {
		taken, err := q.StockAPISymbolTaken(r.Context(), dbq.StockAPISymbolTakenParams{UserID: id.OwnerID, Market: &market, Symbol: symbol})
		if err != nil {
			return err
		}
		if taken {
			return badRequest("此股票代號已存在")
		}
		now := h.d.NowMS()
		return q.StockAPIInsert(r.Context(), dbq.StockAPIInsertParams{
			ID: stockID, UserID: id.OwnerID, Symbol: symbol, Market: &market, Name: name, Currency: &currency, UpdatedAt: &now, StockType: &kind,
		})
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusCreated, struct {
		ID        string `json:"id"`
		Market    string `json:"market"`
		Currency  string `json:"currency"`
		StockType string `json:"stockType"`
	}{stockID, market, currency, kind})
}

func (h handlers) update(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ctx, body, stockID := r.Context(), jsin.Read(r.Body, maxBody), r.PathValue("id")
	recalculated := 0
	err := h.locked(ctx, id, func(tx pgx.Tx, q *dbq.Queries) error {
		recalculated = 0
		old, err := q.StockAPILock(ctx, dbq.StockAPILockParams{ID: stockID, UserID: id.OwnerID})
		if errors.Is(err, pgx.ErrNoRows) {
			return httpapi.Reject(http.StatusNotFound, noStock)
		}
		if err != nil {
			return err
		}
		var price *string
		if v := body["currentPrice"]; v != nil {
			if n := jsin.Number(v); !(n >= 0) || math.IsInf(n, 0) {
				return badRequest("股價必須為大於或等於 0 的數字")
			}
			// Node 直接把原值交給資料庫，所以空字串與 true 通過檢查後仍會在寫入時失敗，回 500。
			raw := jsin.Text(v)
			price = &raw
		}
		before := ""
		if old.StockType != nil {
			before = *old.StockType
		}
		kind, now := cmp.Or(stockType(body), before, "stock"), h.d.NowMS()
		if err := q.StockAPIUpdate(ctx, dbq.StockAPIUpdateParams{
			ID: stockID, UserID: id.OwnerID, Name: text(body["name"]), CurrentPrice: price, StockType: &kind, UpdatedAt: &now,
		}); err != nil || kind == before {
			return err
		}
		market := stocks.TW
		if old.Market != nil {
			market = *old.Market
		}
		recalculated, err = retax(ctx, tx, id.OwnerID, stockID, old.Symbol, kind, market)
		return err
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, struct {
		OK           bool `json:"ok"`
		Recalculated int  `json:"recalculated"`
	}{true, recalculated})
}

func (h handlers) remove(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ctx, stockID := r.Context(), r.PathValue("id")
	err := h.locked(ctx, id, func(_ pgx.Tx, q *dbq.Queries) error {
		_, err := q.StockAPILock(ctx, dbq.StockAPILockParams{ID: stockID, UserID: id.OwnerID})
		if errors.Is(err, pgx.ErrNoRows) {
			return httpapi.Reject(http.StatusNotFound, noStock)
		}
		if err != nil {
			return err
		}
		if err := q.StockAPIDeleteTrades(ctx, dbq.StockAPIDeleteTradesParams{StockID: stockID, UserID: id.OwnerID}); err != nil {
			return err
		}
		if err := q.StockAPIDeleteDividends(ctx, dbq.StockAPIDeleteDividendsParams{StockID: stockID, UserID: id.OwnerID}); err != nil {
			return err
		}
		_, err = q.StockAPIDelete(ctx, dbq.StockAPIDeleteParams{ID: stockID, UserID: id.OwnerID})
		return err
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, done{true})
}

// cleanup 刪除沒有交易也沒有股利的股票。只有定期定額、還沒入帳的股票也會刪除，連同它的計畫，和 Node 相同。
func (h handlers) cleanup(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	var deleted int64
	err := h.locked(r.Context(), id, func(_ pgx.Tx, q *dbq.Queries) (err error) {
		deleted, err = q.StockAPIDeleteUnused(r.Context(), id.OwnerID)
		return err
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, struct {
		Deleted int64 `json:"deleted"`
	}{deleted})
}
