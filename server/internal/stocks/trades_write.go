package stocks

import (
	"context"
	"errors"
	"net/http"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/store"
)

type tradeOK struct {
	OK bool `json:"ok"`
}

func (h tradeHandlers) create(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	f := readTrade(r)
	for _, name := range []string{"stockId", "type", "shares", "price"} {
		if f.date == "" || !jsin.Truthy(f.body[name]) {
			return nil, badRequest("必填欄位未填")
		}
	}
	if err := f.readNumbers(); err != nil {
		return nil, err
	}
	trade := ids.New()
	err := h.d.Store.InTx(r.Context(), func(tx pgx.Tx) error {
		if err := store.LockOwner(r.Context(), tx, "stocks", id.OwnerID); err != nil {
			return err
		}
		return f.insert(r.Context(), tx, id.OwnerID, trade, h.d.NowMS())
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusCreated, struct {
		ID string `json:"id"`
	}{trade})
}

// insert 要在取得 stocks 鎖之後呼叫。檢查順序和 Node 相同。
func (f *tradeForm) insert(ctx context.Context, tx pgx.Tx, ownerID, id string, now int64) error {
	q, stockID := dbq.New(tx), jsin.String(f.body["stockId"])
	stock, err := q.StockTradesStock(ctx, dbq.StockTradesStockParams{ID: stockID, UserID: ownerID})
	if errors.Is(err, pgx.ErrNoRows) {
		return badRequest("股票不存在")
	}
	if err != nil {
		return err
	}
	stockType, market := value(stock.StockType), value(stock.Market)
	if !ValidShares(f.shares, market) {
		return badRequest("股數必須為整數")
	}
	dayTrade := Flag(f.body["dayTrade"])
	if dayTrade {
		if err := f.checkDayTradeKind(stockType, market); err != nil {
			return err
		}
	}
	accountID, securities := "", false
	if v := f.body["accountId"]; jsin.Truthy(v) {
		accountID = jsin.String(v)
		if securities, err = securitiesAccount(ctx, tx, ownerID, accountID); err != nil {
			return err
		}
	}
	if dayTrade {
		if err := f.checkDayTradeAccount(ctx, tx, ownerID, stockID, accountID, "", securities); err != nil {
			return err
		}
	}
	if f.kind == "sell" {
		if err := f.checkHoldings(ctx, tx, ownerID, stockID); err != nil {
			return err
		}
	}
	fee, tax, err := f.charges(ctx, tx, ownerID, stock, dayTrade)
	if err != nil {
		return err
	}
	if f.kind == "sell" {
		covered, err := HasValidDayTradeCoverage(ctx, tx, ownerID, []TradeChange{{
			ID: id, StockID: stockID, Date: f.date, Type: f.kind, Shares: f.shares, Price: f.price,
			AccountID: accountID, DayTrade: dayTrade, Note: f.note,
		}}, nil)
		if err != nil {
			return err
		}
		if !covered {
			return badRequest("此賣出會使同日現股當沖賣出超出現款買進股數")
		}
	}
	return q.StockTradesInsert(ctx, dbq.StockTradesInsertParams{
		ID: id, UserID: ownerID, StockID: stockID, Date: f.date, Type: f.kind, Shares: f.shares, Price: f.price,
		Fee: &fee, Tax: &tax, AccountID: &accountID, Note: &f.note, CreatedAt: &now,
		TaxAutoCalculated: bit(f.tax == nil), DayTrade: bit(dayTrade),
	})
}

func (f *tradeForm) checkHoldings(ctx context.Context, tx pgx.Tx, ownerID, stockID string) error {
	held, err := SharesAtDate(ctx, tx, ownerID, stockID, f.date)
	if err != nil {
		return err
	}
	if held < f.shares {
		return badRequest("賣出股數不可超過 " + f.date + " 當下持有 (" + jsText(held) + " 股)")
	}
	chain, err := ValidateTrade(ctx, tx, ownerID, stockID, f.date, f.kind, f.shares, "")
	if err != nil {
		return err
	}
	if !chain.OK {
		return badRequest(chain.Message("此交易"))
	}
	return nil
}

func (h tradeHandlers) update(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	f := readTrade(r)
	if f.date == "" {
		return nil, badRequest("日期格式無效")
	}
	if err := f.readNumbers(); err != nil {
		return nil, err
	}
	err := h.d.Store.InTx(r.Context(), func(tx pgx.Tx) error {
		if err := store.LockOwner(r.Context(), tx, "stocks", id.OwnerID); err != nil {
			return err
		}
		return f.replace(r.Context(), tx, id.OwnerID, r.PathValue("id"))
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, tradeOK{true})
}

// replace 要在取得 stocks 鎖之後呼叫。檢查順序和新增不同，兩者都照 Node。
func (f *tradeForm) replace(ctx context.Context, tx pgx.Tx, ownerID, id string) error {
	q := dbq.New(tx)
	old, err := q.StockTradesOne(ctx, dbq.StockTradesOneParams{ID: id, UserID: ownerID})
	if errors.Is(err, pgx.ErrNoRows) {
		return httpapi.Reject(http.StatusNotFound, "交易紀錄不存在")
	}
	if err != nil {
		return err
	}
	accountID := value(old.AccountID)
	check, securities := accountID != "", false
	if v, sent := f.body["accountId"]; sent {
		accountID, check = jsin.String(v), jsin.Truthy(v)
	}
	if check {
		if securities, err = securitiesAccount(ctx, tx, ownerID, accountID); err != nil {
			return err
		}
	}
	if IsProtectedTransaction(value(old.Note)) {
		return badRequest("股利合成交易必須透過編輯或刪除對應股利紀錄處理")
	}
	// 和刪除買進用同一個規則：修改後任一天收盤的持股為負就拒絕，包含原本日期到新日期之間的每一天。
	conflict, err := negativeHoldingDate(ctx, tx, ownerID, []string{old.StockID}, []string{id},
		&TradeChange{StockID: old.StockID, Date: f.date, Type: f.kind, Shares: f.shares})
	if err != nil {
		return err
	}
	if conflict != "" {
		return badRequest("修改會造成 " + conflict + " 持有量為負")
	}
	stock, err := q.StockTradesStock(ctx, dbq.StockTradesStockParams{ID: old.StockID, UserID: ownerID})
	if err != nil && !errors.Is(err, pgx.ErrNoRows) { // 找不到股票時當成台股一般股票
		return err
	}
	stockType, market := value(stock.StockType), value(stock.Market)
	if !ValidShares(f.shares, market) {
		return badRequest("股數必須為整數")
	}
	// 舊版 App 不會送 dayTrade，修改賣出時沿用原本的標記。
	dayTrade := f.kind == "sell" && Flag(old.DayTrade)
	if v, sent := f.body["dayTrade"]; sent {
		dayTrade = Flag(v)
	}
	if dayTrade {
		if err := f.checkDayTradeKind(stockType, market); err != nil {
			return err
		}
		if err := f.checkDayTradeAccount(ctx, tx, ownerID, old.StockID, accountID, id, securities); err != nil {
			return err
		}
	}
	covered, err := HasValidDayTradeCoverage(ctx, tx, ownerID, []TradeChange{{
		ID: id, StockID: old.StockID, Date: f.date, Type: f.kind, Shares: f.shares, Price: f.price,
		AccountID: accountID, DayTrade: dayTrade, Note: f.note, LinkedDividendID: value(old.LinkedDividendID),
	}}, nil)
	if err != nil {
		return err
	}
	if !covered {
		return badRequest("此修改會使同日現股當沖賣出超出現款買進股數")
	}
	fee, tax, err := f.charges(ctx, tx, ownerID, stock, dayTrade)
	if err != nil {
		return err
	}
	return q.StockTradesUpdate(ctx, dbq.StockTradesUpdateParams{
		ID: id, UserID: ownerID, Date: f.date, Type: f.kind, Shares: f.shares, Price: f.price,
		Fee: &fee, Tax: &tax, AccountID: &accountID, Note: &f.note, TaxAutoCalculated: bit(f.tax == nil), DayTrade: bit(dayTrade),
	})
}

func (h tradeHandlers) remove(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	if _, err := DeleteTransactions(r.Context(), h.d.Store, id.OwnerID, []string{r.PathValue("id")}); err != nil {
		return nil, deletionError(err,
			"股利合成交易必須透過刪除對應股利紀錄連動處理，請至「股利紀錄」頁刪除",
			"不可刪除此交易，因為它是現股當沖賣出的必要同日買進數量")
	}
	return httpapi.JSON(http.StatusOK, tradeOK{true}) // 找不到這筆交易時也是 200
}

func (h tradeHandlers) removeBatch(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	list, _ := jsin.Read(r.Body, maxTradeBody)["ids"].([]any)
	if len(list) == 0 {
		return nil, badRequest("請選擇要刪除的紀錄")
	}
	deleted, err := DeleteTransactions(r.Context(), h.d.Store, id.OwnerID, texts(list))
	if err != nil {
		return nil, deletionError(err,
			"股票股利／股利再投資的合成交易必須透過刪除對應股利紀錄連動處理，請至「股利紀錄」頁刪除",
			"不可刪除這些交易，因為它們包含現股當沖賣出的必要同日買進數量")
	}
	return httpapi.JSON(http.StatusOK, struct {
		Deleted int64 `json:"deleted"`
	}{deleted})
}
