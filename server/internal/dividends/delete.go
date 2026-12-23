package dividends

import (
	"context"
	"net/http"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/stocks"
	"github.com/es94111/AssetPilot/server/internal/store"
)

const batchAction = "批次刪除"

type removedBody struct {
	OK       bool `json:"ok"`
	StockBuy bool `json:"linkedTransactionDeleted"`
	DripBuy  bool `json:"dripTransactionDeleted"`
}

func (h handlers) remove(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ctx, dividendID := r.Context(), r.PathValue("id")
	var out removedBody
	err := h.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		if err := store.LockOwner(ctx, tx, "stocks", id.OwnerID); err != nil {
			return err
		}
		old, err := one(ctx, tx, id.OwnerID, dividendID)
		if err != nil {
			return err
		}
		attached, err := attachedBuys(ctx, tx, id.OwnerID, target{dividendID, old.StockID, old.Date, value(old.StockDividendShares)}, "刪除")
		if err != nil {
			return err
		}
		out = removedBody{OK: true, StockBuy: attached.legacy != nil}
		for _, b := range attached.linked {
			if isDrip(b) {
				out.DripBuy = true
			} else {
				out.StockBuy = true
			}
		}
		buys := attached.ids()
		if err := checkRemoval(ctx, tx, id.OwnerID, old.StockID, []string{dividendID}, buys, "刪除此股利"); err != nil {
			return err
		}
		_, _, err = deleteRows(ctx, tx, id.OwnerID, []string{dividendID}, buys)
		return err
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, out)
}

// checkRemoval 確認拿掉這些股利與合成買進後，沒有一天的收盤持股變成負數或更負。
func checkRemoval(ctx context.Context, tx pgx.Tx, ownerID, stockID string, dividendIDs, buys []string, action string) error {
	worse, err := stocks.FindWorsenedHolding(ctx, tx, ownerID, []string{stockID}, stocks.HoldingChanges{RemovedTrades: buys, RemovedDividends: dividendIDs})
	if err == nil && worse != nil {
		err = conflict(worse.Message(action))
	}
	return err
}

func deleteRows(ctx context.Context, tx pgx.Tx, ownerID string, dividendIDs, buys []string) (deleted, linked int64, err error) {
	q := dbq.New(tx)
	if len(buys) > 0 {
		if linked, err = q.DividendsDeleteBuys(ctx, dbq.DividendsDeleteBuysParams{UserID: ownerID, Ids: buys}); err != nil {
			return 0, 0, err
		}
	}
	deleted, err = q.DividendsDelete(ctx, dbq.DividendsDeleteParams{UserID: ownerID, Ids: dividendIDs})
	return deleted, linked, err
}

type batchBody struct {
	Deleted int64 `json:"deleted"`
	Linked  int64 `json:"linkedDeleted"`
}

func (h handlers) removeBatch(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	list, _ := jsin.Read(r.Body, maxBody)["ids"].([]any)
	if len(list) == 0 {
		return nil, badRequest("請選擇要刪除的紀錄")
	}
	wanted := make([]string, len(list))
	for i, v := range list {
		wanted[i] = jsin.Text(v)
	}
	var out batchBody
	err := h.d.Store.InTx(r.Context(), func(tx pgx.Tx) error {
		if err := store.LockOwner(r.Context(), tx, "stocks", id.OwnerID); err != nil {
			return err
		}
		var err error
		out, err = deleteBatch(r.Context(), tx, id.OwnerID, wanted)
		return err
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, out)
}

// deleteBatch 先替整批找出合成買進，再逐檔以「全部刪完」的結果檢查持股，都通過才刪除。
func deleteBatch(ctx context.Context, tx pgx.Tx, ownerID string, wanted []string) (batchBody, error) {
	rows, err := dbq.New(tx).DividendsByIDs(ctx, dbq.DividendsByIDsParams{UserID: ownerID, Ids: wanted})
	if err != nil {
		return batchBody{}, err
	}
	found := make(map[string]target, len(rows))
	for _, d := range rows {
		found[d.ID] = target{d.ID, d.StockID, d.Date, value(d.StockDividendShares)}
	}
	var targets []target // 依請求的順序，有好幾個問題時才會和 Node 回報同一個
	var dividendIDs []string
	for _, id := range wanted {
		if d, ok := found[id]; ok {
			delete(found, id) // 重複的只算一次
			targets = append(targets, d)
			dividendIDs = append(dividendIDs, id)
		}
	}
	linked, err := linkedBuys(ctx, tx, ownerID, dividendIDs)
	if err != nil {
		return batchBody{}, err
	}
	lots := &legacyLots{tx: tx, ownerID: ownerID, action: batchAction}
	var stockIDs, buys []string
	byStock := map[string][]string{}
	for _, d := range targets {
		legacy, err := lots.find(ctx, d, linked[d.id])
		if err != nil {
			return batchBody{}, err
		}
		if _, ok := byStock[d.stockID]; !ok {
			stockIDs = append(stockIDs, d.stockID)
		}
		ids := attachment{linked[d.id], legacy}.ids()
		byStock[d.stockID] = append(byStock[d.stockID], ids...)
		buys = append(buys, ids...)
	}
	for _, stockID := range stockIDs {
		if err := checkRemoval(ctx, tx, ownerID, stockID, dividendIDs, byStock[stockID], "批次刪除"); err != nil {
			return batchBody{}, err
		}
	}
	deleted, removed, err := deleteRows(ctx, tx, ownerID, dividendIDs, buys)
	return batchBody{deleted, removed}, err
}
