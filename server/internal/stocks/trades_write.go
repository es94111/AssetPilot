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
	ref, ok := f.body.ClientRef()
	if !ok {
		return nil, badRequest(jsin.BadClientRef)
	}
	out := createdTrade{ID: ids.New()}
	if ref != "" {
		out.ID = ids.FromRef("stock-transaction", id.OwnerID, ref)
	}
	err := h.d.Store.InTx(r.Context(), func(tx pgx.Tx) error {
		if err := store.LockOwner(r.Context(), tx, "stocks", id.OwnerID); err != nil {
			return err
		}
		if ref != "" { // 要在檢查以前：第一次可能已經賣光，再檢查一次會說股數不夠
			booked, err := dbq.New(tx).StockTradesBooked(r.Context(), dbq.StockTradesBookedParams{ID: out.ID, UserID: id.OwnerID})
			if out.Inserted = new(!booked); err != nil || booked {
				return err
			}
		}
		return f.insert(r.Context(), tx, id.OwnerID, out.ID, h.d.NowMS())
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusCreated, out)
}

type createdTrade struct {
	ID       string `json:"id"`
	Inserted *bool  `json:"inserted,omitempty"` // 有送 clientRef 才有，false 代表這是第一次送出時存好的那一筆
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
			AccountID: accountID, DayTrade: dayTrade,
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
	held, err := SharesAtClose(ctx, tx, ownerID, stockID, f.date)
	if err != nil {
		return err
	}
	if held < f.shares {
		return badRequest("賣出股數不可超過 " + f.date + " 當下持有 (" + jsText(held) + " 股)")
	}
	conflict, err := FindWorsenedHolding(ctx, tx, ownerID, []string{stockID}, HoldingChanges{
		AddedTrades: []TradeShares{{Date: f.date, Type: f.kind, Shares: f.shares, Price: f.price}},
	})
	if err != nil {
		return err
	}
	if conflict != nil {
		return badRequest(conflict.Message("此交易"))
	}
	return nil
}

func (h tradeHandlers) update(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	f := readTrade(r)
	if f.date == "" {
		return nil, badRequest("日期格式無效")
	}
	if f.kind == "buy" && WrittenZero(f.body["price"]) {
		var err error
		if f.zeroPrice, err = dbq.New(h.d.Store.Pool).StockTradesZeroPriceBuy(r.Context(), dbq.StockTradesZeroPriceBuyParams{ID: r.PathValue("id"), UserID: id.OwnerID}); err != nil {
			return nil, err
		}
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
	// 舊版 App 不會送 dayTrade，修改賣出時沿用原本的標記。
	dayTrade := f.kind == "sell" && Flag(old.DayTrade)
	if v, sent := f.body["dayTrade"]; sent {
		dayTrade = Flag(v)
	}
	// 只改備註、費用或價格時，持股與當沖都不受影響。舊帳就算本來有問題也要能存。
	sameShares := f.shares == old.Shares
	untouched := sameShares && f.date == old.Date && f.kind == old.Type && accountID == value(old.AccountID) && dayTrade == Flag(old.DayTrade) &&
		check == (accountID != "") // accountId 送成物件時文字是空的，要照樣檢查
	if check && !untouched {
		if securities, err = securitiesAccount(ctx, tx, ownerID, accountID); err != nil {
			return err
		}
	}
	if f.price == 0 && !(old.Type == "buy" && old.Price == 0) { // 等鎖的時候被別人改過
		return badRequest("價格必須為正數")
	}
	if old.FromDividend {
		return badRequest("股利合成交易必須透過編輯或刪除對應股利紀錄處理")
	}
	conflict, err := FindWorsenedHolding(ctx, tx, ownerID, []string{old.StockID}, HoldingChanges{
		RemovedTrades: []string{id},
		AddedTrades:   []TradeShares{{f.date, f.kind, f.shares, f.price, f.note, value(old.LinkedDividendID)}},
	})
	if err != nil {
		return err
	}
	if conflict != nil {
		return badRequest("修改會造成 " + conflict.Date + " 持有量為負")
	}
	stock, err := q.StockTradesStock(ctx, dbq.StockTradesStockParams{ID: old.StockID, UserID: ownerID})
	if err != nil && !errors.Is(err, pgx.ErrNoRows) { // 找不到股票時當成台股一般股票
		return err
	}
	stockType, market := value(stock.StockType), value(stock.Market)
	if !sameShares && !ValidShares(f.shares, market) {
		return badRequest("股數必須為整數")
	}
	if dayTrade && !untouched {
		if err := f.checkDayTradeKind(stockType, market); err != nil {
			return err
		}
		if err := f.checkDayTradeAccount(ctx, tx, ownerID, old.StockID, accountID, id, securities); err != nil {
			return err
		}
	}
	if !untouched {
		covered, err := HasValidDayTradeCoverage(ctx, tx, ownerID, []TradeChange{{
			ID: id, StockID: old.StockID, Date: f.date, Type: f.kind, Shares: f.shares, Price: f.price,
			AccountID: accountID, DayTrade: dayTrade, LinkedDividendID: value(old.LinkedDividendID),
		}}, nil)
		if err != nil {
			return err
		}
		if !covered {
			return badRequest("此修改會使同日現股當沖賣出超出現款買進股數")
		}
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
