package dividends

import (
	"context"
	"errors"
	"math"
	"net/http"
	"strings"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/stocks"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// form 是新增與修改共用的欄位。
type form struct {
	body         jsin.Body
	date         string
	cash, shares float64
	accountID    string
	hasAccount   bool // accountId 有填。填了看不懂的內容時 accountID 是空字串，一樣要檢查
	note         string
}

func readForm(r *http.Request) *form {
	body := jsin.Read(r.Body, maxBody)
	return &form{
		body: body, date: usertime.NormalizeDate(jsin.String(body["date"])), cash: amount(body["cashDividend"]),
		shares: amount(body["stockDividendShares"]), accountID: jsin.String(body["accountId"]),
		hasAccount: jsin.Truthy(body["accountId"]), note: jsin.String(body["note"]),
	}
}

// amount 讀取股利金額或股數，沒填是 0，不是數字時是 NaN。
func amount(v any) float64 {
	if v == nil || jsin.Trim(jsin.Text(v)) == "" {
		return 0
	}
	return jsin.Number(v)
}

func (f *form) validAmounts() bool {
	return f.cash >= 0 && f.shares >= 0 && !math.IsInf(f.cash, 0) && !math.IsInf(f.shares, 0)
}

// lock 依全站的順序取得這次會用到的鎖。
func (f *form) lock(ctx context.Context, tx pgx.Tx, ownerID string) error {
	if f.hasAccount {
		if err := store.LockOwner(ctx, tx, "accounts", ownerID); err != nil {
			return err
		}
	}
	return store.LockOwner(ctx, tx, "stocks", ownerID)
}

func (f *form) checkAccount(ctx context.Context, tx pgx.Tx, ownerID string) error {
	if !f.hasAccount {
		return nil
	}
	_, err := dbq.New(tx).StockTradesAccount(ctx, dbq.StockTradesAccountParams{ID: f.accountID, UserID: ownerID})
	if errors.Is(err, pgx.ErrNoRows) {
		return badRequest("帳戶不存在或無權限")
	}
	return err
}

// record 組出股利與合成買進的內容。合成買進的帳戶與備註格式照 Node。
func (f *form) record(stockID string, drip stocks.Drip) Record {
	account := &f.accountID
	if !f.hasAccount {
		account = nil
	}
	return Record{
		StockID: stockID, Date: f.date, Cash: f.cash, StockShares: f.shares, Drip: drip, AccountID: account, Note: f.note,
		StockBuy: Buy{Note: jsin.Trim(StockNotePrefix + " | " + f.note)},
		DripBuy: Buy{AccountID: account, Note: jsin.Trim(stocks.DripNotePrefix + " | 每股 $" +
			jsin.Text(drip.ReinvestPrice) + " | " + f.note)},
	}
}

func validateDrip(in stocks.DripInput) (stocks.Drip, error) {
	drip, err := stocks.ValidateDrip(in)
	if invalid, ok := errors.AsType[stocks.InputError](err); ok {
		err = badRequest(invalid.Error())
	}
	return drip, err
}

type createdBody struct {
	ID         string  `json:"id"`
	StockBuyID *string `json:"synthTxId"`
	DripBuyID  *string `json:"dripTxId"`
	Inserted   *bool   `json:"inserted,omitempty"` // 有送 clientRef 才有，false 代表這是第一次送出時存好的那一筆
}

func (h handlers) create(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	f := readForm(r)
	if !jsin.Truthy(f.body["stockId"]) || f.date == "" {
		return nil, badRequest("必填欄位未填")
	}
	if !f.validAmounts() {
		return nil, badRequest("股利不可為負")
	}
	if f.cash == 0 && f.shares == 0 {
		return nil, badRequest("現金股利與股票股利至少填一項")
	}
	ref, ok := f.body.ClientRef()
	if !ok {
		return nil, badRequest(jsin.BadClientRef)
	}
	dividendID := ""
	if ref != "" {
		dividendID = ids.FromRef("stock-dividend", id.OwnerID, ref)
	}
	var saved Saved
	var inserted *bool
	err := h.d.Store.InTx(r.Context(), func(tx pgx.Tx) error {
		if err := f.lock(r.Context(), tx, id.OwnerID); err != nil {
			return err
		}
		if ref != "" {
			found, booked, err := findSaved(r.Context(), tx, id.OwnerID, dividendID)
			if inserted = new(!booked); err != nil || booked {
				saved = found
				return err
			}
		}
		var err error
		saved, err = f.insert(r.Context(), tx, id.OwnerID, dividendID, NewClock(h.d.NowMS))
		return err
	})
	if err != nil {
		return nil, err
	}
	optional := func(id string) *string {
		if id == "" {
			return nil
		}
		return &id
	}
	return httpapi.JSON(http.StatusCreated, createdBody{saved.ID, optional(saved.StockBuyID), optional(saved.DripBuyID), inserted})
}

// findSaved 找出帶同一個 clientRef 存好的股利與它的合成買進。要在取得鎖之後呼叫，同時送出的兩次才會有先後。
func findSaved(ctx context.Context, tx pgx.Tx, ownerID, id string) (saved Saved, booked bool, err error) {
	q := dbq.New(tx)
	_, err = q.DividendsOne(ctx, dbq.DividendsOneParams{ID: id, UserID: ownerID})
	if errors.Is(err, pgx.ErrNoRows) {
		return Saved{}, false, nil
	}
	if err != nil {
		return Saved{}, false, err
	}
	buys, err := q.DividendsLinkedBuys(ctx, dbq.DividendsLinkedBuysParams{UserID: ownerID, DividendIds: []string{id}})
	saved.ID = id
	for _, b := range buys {
		if b.Price == 0 {
			saved.StockBuyID = b.ID
		} else {
			saved.DripBuyID = b.ID
		}
	}
	return saved, true, err
}

// insert 要在取得鎖之後呼叫。檢查順序和 Node 相同。id 是空字串時產生新的識別碼。
func (f *form) insert(ctx context.Context, tx pgx.Tx, ownerID, id string, clock *Clock) (Saved, error) {
	stockID := jsin.String(f.body["stockId"])
	stock, err := dbq.New(tx).StockTradesStock(ctx, dbq.StockTradesStockParams{ID: stockID, UserID: ownerID})
	if errors.Is(err, pgx.ErrNoRows) {
		return Saved{}, badRequest("股票不存在")
	}
	if err != nil {
		return Saved{}, err
	}
	if f.cash > 0 && !f.hasAccount {
		return Saved{}, badRequest("入款帳戶為必填（含現金股利時）")
	}
	if err := f.checkAccount(ctx, tx, ownerID); err != nil {
		return Saved{}, err
	}
	drip, err := validateDrip(stocks.DripInput{
		Reinvest: f.body["reinvest"], CashDividend: f.cash, Market: value(stock.Market),
		ReinvestShares: jsin.Number(f.body["reinvestShares"]), ReinvestPrice: jsin.Number(f.body["reinvestPrice"]),
	})
	if err != nil {
		return Saved{}, err
	}
	record := f.record(stockID, drip)
	record.ID = id
	return Insert(ctx, tx, ownerID, record, clock)
}

type okBody struct {
	OK bool `json:"ok"`
}

func (h handlers) update(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	f := readForm(r)
	if f.date == "" {
		return nil, badRequest("日期格式無效")
	}
	if !f.validAmounts() {
		return nil, badRequest("股利必須為有限且不可為負的數值")
	}
	err := h.d.Store.InTx(r.Context(), func(tx pgx.Tx) error {
		if err := f.lock(r.Context(), tx, id.OwnerID); err != nil {
			return err
		}
		return f.replace(r.Context(), tx, id.OwnerID, r.PathValue("id"), NewClock(h.d.NowMS))
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, okBody{true})
}

// one 讀取一筆股利，要在取得 stocks 鎖之後呼叫。
func one(ctx context.Context, tx pgx.Tx, ownerID, id string) (dbq.DividendsOneRow, error) {
	d, err := dbq.New(tx).DividendsOne(ctx, dbq.DividendsOneParams{ID: id, UserID: ownerID})
	if errors.Is(err, pgx.ErrNoRows) {
		err = httpapi.Reject(http.StatusNotFound, "股利紀錄不存在")
	}
	return d, err
}

// replace 要在取得鎖之後呼叫。合成買進會刪掉重建，沿用原本的識別碼與建立時間，
// 先進先出的順序才不會因為修改而改變。
func (f *form) replace(ctx context.Context, tx pgx.Tx, ownerID, id string, clock *Clock) error {
	if err := f.checkAccount(ctx, tx, ownerID); err != nil {
		return err
	}
	old, err := one(ctx, tx, ownerID, id)
	if err != nil {
		return err
	}
	q := dbq.New(tx)
	stock, err := q.StockTradesStock(ctx, dbq.StockTradesStockParams{ID: old.StockID, UserID: ownerID})
	if err != nil && !errors.Is(err, pgx.ErrNoRows) { // 找不到股票時當成台股
		return err
	}
	in := stocks.DripInput{
		Reinvest: old.Reinvest, CashDividend: f.cash, ReinvestShares: value(old.ReinvestShares),
		ReinvestPrice: value(old.ReinvestPrice), Market: value(stock.Market),
	}
	if v, sent := f.body["reinvest"]; sent {
		in.Reinvest = v
	}
	if v := f.body["reinvestShares"]; v != nil {
		in.ReinvestShares = jsin.Number(v)
	}
	if v := f.body["reinvestPrice"]; v != nil {
		in.ReinvestPrice = jsin.Number(v)
	}
	drip, err := validateDrip(in)
	if err != nil {
		return err
	}
	attached, err := attachedBuys(ctx, tx, ownerID, target{id, old.StockID, old.Date, value(old.StockDividendShares)}, "更新")
	if err != nil {
		return err
	}

	record := f.record(old.StockID, drip)
	if b := attached.legacy; b != nil {
		record.StockBuy.keep(b.ID, b.CreatedAt)
	}
	for _, b := range attached.linked { // 有連結的優先於舊版
		if strings.HasPrefix(value(b.Note), "[SYNTH] 股票股利") {
			record.StockBuy.keep(b.ID, b.CreatedAt)
			break
		}
	}
	for _, b := range attached.linked {
		if isDrip(b) {
			record.DripBuy.keep(b.ID, b.CreatedAt)
			break
		}
	}
	stockBuy, dripBuy := record.buys(clock)
	var added []stocks.TradeShares
	if stockBuy != nil {
		added = append(added, stocks.TradeShares{Date: f.date, Type: "buy", Shares: f.shares, DividendID: id})
	}
	if dripBuy != nil {
		added = append(added, stocks.TradeShares{Date: f.date, Type: "buy", Shares: drip.ReinvestShares, Price: drip.ReinvestPrice, DividendID: id})
	}
	removed := attached.ids()
	conflict, err := stocks.FindWorsenedHolding(ctx, tx, ownerID, []string{old.StockID}, stocks.HoldingChanges{
		RemovedTrades: removed, AddedTrades: added,
		RemovedDividends: []string{id}, AddedDividends: []stocks.DividendShares{{ID: id, Date: f.date, Shares: f.shares}},
	})
	if err != nil {
		return err
	}
	if conflict != nil {
		return badRequest(conflict.Message("此股利變更"))
	}
	err = q.DividendsUpdate(ctx, dbq.DividendsUpdateParams{
		ID: id, UserID: ownerID, Date: f.date, CashDividend: &f.cash, StockDividendShares: &f.shares, AccountID: &f.accountID, Note: &f.note,
		Reinvest: record.reinvest(), ReinvestShares: &drip.ReinvestShares, ReinvestPrice: &drip.ReinvestPrice,
	})
	if err != nil {
		return err
	}
	if _, err := q.DividendsDeleteBuys(ctx, dbq.DividendsDeleteBuysParams{UserID: ownerID, Ids: removed}); err != nil {
		return err
	}
	// Node 修改時，股票股利的合成買進會帶上帳戶；新增時則是 NULL。
	if stockBuy != nil {
		stockBuy.AccountID = record.AccountID
	}
	return record.insertBuys(ctx, tx, ownerID, id, stockBuy, dripBuy)
}

func (b *Buy) keep(id string, createdAt *int64) { b.ID, b.KeepTime, b.CreatedAt = id, true, createdAt }
