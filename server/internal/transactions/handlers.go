package transactions

import (
	"cmp"
	"context"
	"errors"
	"math"
	"net/http"
	"regexp"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/rates"
	"github.com/es94111/AssetPilot/server/internal/tags"
	"github.com/es94111/AssetPilot/server/internal/usertime"
	"github.com/es94111/AssetPilot/server/internal/webhooks"
)

// bodyLimit 是請求內容的上限。備註沒有長度限制，所以留得比較寬。
const bodyLimit = 1 << 20

// clientRef 是離線記帳的重送識別碼，格式不對時當成沒有送。
var clientRef = regexp.MustCompile(`\A[a-f0-9]{32}\z`)

type handlers struct{ d *core.Deps }

// Register 登記交易的清單、新增、明細、修改、刪除與轉帳。
func Register(rt *httpapi.Router, d *core.Deps) {
	h := handlers{d}
	const group, one = "transactions", "/api/transactions/{txId}"
	rt.API(group, "GET /api/transactions", d.Access.User(h.list))
	rt.API(group, "POST /api/transactions", d.Access.LedgerWrite(h.create))
	rt.API(group, "GET "+one, d.Access.User(h.get))
	rt.API(group, "PUT "+one, d.Access.LedgerWrite(h.update))
	rt.API(group, "PATCH "+one, d.Access.LedgerWrite(h.update))
	rt.API(group, "DELETE "+one, d.Access.LedgerWrite(h.delete))
	rt.API(group, "POST /api/transactions/transfer", d.Access.LedgerWrite(h.transfer))
	rt.API(group, "POST /api/transfers", d.Access.LedgerWrite(h.transfer))

	apitoken.BindLedger(rt, d, "POST /api/transactions", h.create, apitoken.ActivityWrite, apitoken.TransactionsWrite)
	apitoken.BindLedger(rt, d, "GET /api/transactions", h.list, apitoken.ActivityRead, apitoken.TransactionsRead, apitoken.InvoicesRead)
	apitoken.BindLedger(rt, d, "GET /api/transactions/{txId}", h.get, apitoken.ActivityRead, apitoken.TransactionsRead, apitoken.FilesRead, apitoken.InvoicesRead)
	apitoken.BindLedger(rt, d, "PUT /api/transactions/{txId}", h.update, apitoken.ActivityWrite, apitoken.TransactionsWrite)
	apitoken.BindLedger(rt, d, "DELETE /api/transactions/{txId}", h.delete, apitoken.ActivityWrite, apitoken.TransactionsWrite)
	apitoken.BindLedger(rt, d, "POST /api/transactions/transfer", h.transfer, apitoken.ActivityWrite, apitoken.TransactionsWrite)
}

func (h handlers) create(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ctx, body := r.Context(), jsin.Read(r.Body, bodyLimit)
	var (
		result IncomeExpenseResult
		notify func()
	)
	err := h.d.Store.InTx(ctx, func(tx pgx.Tx) (err error) {
		notify = nil
		if err := Lock(ctx, tx, id.OwnerID); err != nil {
			return err
		}
		result, notify, err = h.insert(ctx, tx, id, body)
		return err
	})
	if err != nil {
		return nil, err
	}
	if notify != nil {
		notify()
	}
	return httpapi.JSON(http.StatusCreated, result)
}

func (h handlers) insert(ctx context.Context, tx pgx.Tx, id auth.Identity, body jsin.Body) (IncomeExpenseResult, func(), error) {
	none := IncomeExpenseResult{}
	// 上次其實已經成功、只是沒收到回應時，就算帳戶或分類後來改了也要回報成功，所以最先檢查。
	ref := refOf(body)
	if previous, err := FindByClientRef(ctx, tx, id.OwnerID, ref); previous != nil || err != nil {
		return deref(previous), nil, err
	}
	in := IncomeExpenseInput{
		OwnerID: id.OwnerID, CategoryID: truthy(body["categoryId"]), AccountID: truthy(body["accountId"]),
		Note: truthy(body["note"]), ExcludeFromStats: jsin.Truthy(body["excludeFromStats"]), ClientRef: ref,
	}
	var err error
	if in.Date, err = h.date(id, body["date"]); err != nil {
		return none, nil, err
	}
	if in.Date == "" {
		return none, nil, httpapi.Reject(http.StatusBadRequest, "日期格式無效")
	}
	in.Type, _ = body["type"].(string)
	switch {
	case isTransfer(in.Type): // 只有一半的轉帳會讓總資產憑空增減
		return none, nil, httpapi.Reject(http.StatusBadRequest, "轉帳請用轉帳功能新增，才會同時記下轉出與轉入")
	case !tags.Taggable(in.Type):
		return none, nil, httpapi.Reject(http.StatusBadRequest, "交易類型無效")
	}
	plain := func(message string) error { return httpapi.Reject(http.StatusBadRequest, message) }
	err = checkPlaces(ctx, tx, id.OwnerID, in.Type, in.CategoryID, in.AccountID, "", false, func(_, message string) error { return plain(message) })
	if err != nil {
		return none, nil, err
	}
	converted, twd, fee, err := price(ctx, tx, id.OwnerID, in.AccountID, body, plain)
	if err != nil {
		return none, nil, err
	}
	in.TWD, in.FXFee = twd, fee
	in.Currency, in.OriginalAmount, in.FXRate = converted.Currency, converted.OriginalAmount, converted.FxRate

	tagIDs := tags.DedupeIDs(body["tagIds"])
	if len(tagIDs) > 0 {
		if err := tags.AssertUsable(ctx, tx, id.OwnerID, tagIDs, true); err != nil {
			return none, nil, err
		}
	}
	result, err := InsertIncomeExpense(ctx, tx, h.d.NowMS(), in)
	if err != nil || !result.Inserted {
		return result, nil, err
	}
	if len(tagIDs) > 0 {
		_, err := tags.SetForTransaction(ctx, tx, id.OwnerID, result.ID, tagIDs, h.d.NowMS())
		// 和 Node 一樣，標籤太多時交易照樣建立，只是沒有標籤。這個檢查在寫入之前，交易仍可使用。
		if _, ok := errors.AsType[*tags.Error](err); err != nil && !ok {
			return none, nil, err
		}
	}
	notify, err := emit(ctx, tx, h.d, id.OwnerID, webhooks.TransactionCreated, webhooks.TransactionEventRow{
		ID: result.ID, Type: in.Type, Amount: in.TWD, Currency: &in.Currency, Date: in.Date,
		AccountID: optional(in.AccountID), CategoryID: optional(in.CategoryID), Note: in.Note,
	})
	return result, notify, err
}

// date 沒有填日期時用使用者時區的今天，看不懂時回傳空字串。
func (h handlers) date(id auth.Identity, raw any) (string, error) {
	if raw == nil || jsin.Trim(jsin.Text(raw)) == "" {
		return usertime.Today(h.d.Now(), id.Timezone)
	}
	return usertime.NormalizeDate(jsin.Text(raw)), nil
}

func refOf(body jsin.Body) string {
	if ref, _ := body["clientRef"].(string); clientRef.MatchString(ref) {
		return ref
	}
	return ""
}

func (h handlers) update(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ctx, body := r.Context(), jsin.Read(r.Body, bodyLimit)
	var updated Updated
	err := h.d.Store.InTx(ctx, func(tx pgx.Tx) (err error) {
		if err := Lock(ctx, tx, id.OwnerID); err != nil {
			return err
		}
		updated, err = Update(ctx, tx, h.d, UpdateInput{OwnerID: id.OwnerID, TxID: r.PathValue("txId"), Body: body})
		return err
	})
	if err != nil {
		return nil, err
	}
	updated.AfterCommit()
	return httpapi.JSON(http.StatusOK, struct {
		OK        bool    `json:"ok"`
		FXFee     float64 `json:"fxFee"`
		UpdatedAt int64   `json:"updatedAt"`
	}{true, updated.FXFee, updated.Transaction.UpdatedAt})
}

func (h handlers) delete(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ctx, body := r.Context(), jsin.Read(r.Body, bodyLimit)
	var deleted Deleted
	err := h.d.Store.InTx(ctx, func(tx pgx.Tx) (err error) {
		if err := Lock(ctx, tx, id.OwnerID); err != nil {
			return err
		}
		deleted, err = Delete(ctx, tx, h.d, DeleteInput{
			OwnerID: id.OwnerID, TxID: r.PathValue("txId"),
			ExpectedUpdatedAt: first(body, "expectedUpdatedAt", "expected_updated_at"),
		})
		return err
	})
	if err != nil {
		return nil, err
	}
	deleted.AfterCommit()
	return httpapi.JSON(http.StatusOK, map[string]bool{"ok": true})
}

func (h handlers) transfer(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ctx, body := r.Context(), jsin.Read(r.Body, bodyLimit)
	from, to := first(body, "fromAccountId", "fromId"), first(body, "toAccountId", "toId")
	if !jsin.Truthy(from) || !jsin.Truthy(to) {
		return nil, httpapi.Reject(http.StatusBadRequest, "缺少帳戶資訊")
	}
	in := TransferInput{
		OwnerID: id.OwnerID, FromAccountID: jsin.Text(from), ToAccountID: jsin.Text(to),
		OriginalAmount: jsin.Number(body["amount"]), Note: cmp.Or(truthy(body["note"]), "轉帳"), ClientRef: refOf(body),
	}
	if in.FromAccountID == in.ToAccountID {
		return nil, httpapi.Reject(http.StatusBadRequest, "轉出與轉入帳戶不可相同")
	}
	if math.IsInf(in.OriginalAmount, 0) || !(in.OriginalAmount > 0) {
		return nil, httpapi.Reject(http.StatusBadRequest, "金額必須大於 0")
	}
	var pair TransferPair
	err := h.d.Store.InTx(ctx, func(tx pgx.Tx) (err error) {
		if err := Lock(ctx, tx, id.OwnerID); err != nil {
			return err
		}
		if in.FromCurrency, err = currencyOf(ctx, tx, id.OwnerID, in.FromAccountID); err != nil {
			return err
		}
		if in.ToCurrency, err = currencyOf(ctx, tx, id.OwnerID, in.ToAccountID); err != nil {
			return err
		}
		if in.FromCurrency != in.ToCurrency {
			return httpapi.RejectBody(http.StatusUnprocessableEntity, map[string]string{
				"error": "CrossCurrencyTransfer", "message": "跨幣別請分開記一筆支出 + 一筆收入",
			})
		}
		converted, err := rates.Convert(ctx, tx, id.OwnerID, in.OriginalAmount, in.FromCurrency, "")
		if bad, ok := errors.AsType[rates.InputError](err); ok {
			return httpapi.Reject(http.StatusBadRequest, bad.Error())
		}
		if err != nil {
			return err
		}
		in.TWD, in.FXRate = converted.TWD, converted.FxRate
		if in.Date, err = h.date(id, body["date"]); err != nil {
			return err
		}
		if in.Date == "" {
			return invalid("date", "日期格式無效")
		}
		pair, err = InsertTransferPair(ctx, tx, h.d.NowMS(), in)
		return err
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusCreated, struct {
		TransferPair
		OK bool `json:"ok"`
	}{pair, true})
}

func currencyOf(ctx context.Context, tx pgx.Tx, ownerID, accountID string) (string, error) {
	a, err := dbq.New(tx).TransactionsAccount(ctx, dbq.TransactionsAccountParams{ID: accountID, UserID: ownerID})
	if errors.Is(err, pgx.ErrNoRows) {
		return "", httpapi.Reject(http.StatusNotFound, "NotFound")
	}
	return money.NormalizeCurrency(a.Currency), err
}
