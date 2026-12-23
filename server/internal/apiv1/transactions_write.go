package apiv1

import (
	"cmp"
	"context"
	"errors"
	"math"
	"net/http"
	"strings"

	"github.com/cockroachdb/apd/v3"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"

	"github.com/es94111/AssetPilot/server/internal/accounts"
	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/rates"
	"github.com/es94111/AssetPilot/server/internal/tags"
	"github.com/es94111/AssetPilot/server/internal/transactions"
	"github.com/es94111/AssetPilot/server/internal/usertime"
	"github.com/es94111/AssetPilot/server/internal/webhooks"
)

// createdTransaction 是新增後的回應，比清單少了 originalAmount 與 updatedAt。
type createdTransaction struct {
	ID               string  `json:"id"`
	Type             string  `json:"type"`
	Amount           float64 `json:"amount"`
	Currency         string  `json:"currency"`
	Date             string  `json:"date"`
	CategoryID       *string `json:"categoryId"`
	AccountID        *string `json:"accountId"`
	Note             string  `json:"note"`
	ExcludeFromStats bool    `json:"excludeFromStats"`
}

func (h handlers) createTransaction(r *http.Request, token apitoken.Token) (*httpapi.Response, error) {
	ctx := r.Context()
	body, err := apitoken.ReadBody(r)
	if err != nil {
		return nil, err
	}
	in := transactions.IncomeExpenseInput{
		Type: truthy(body["type"]), CategoryID: truthy(body["categoryId"]), AccountID: truthy(body["accountId"]),
		Note: truthy(body["note"]), ExcludeFromStats: jsin.Truthy(body["excludeFromStats"]),
	}
	if !tags.Taggable(in.Type) {
		return nil, invalid("", "type 必須為 income 或 expense")
	}
	scope, err := h.tokens.Ledger(r, token, body, true)
	if err != nil {
		return nil, err
	}
	in.OwnerID = scope.OwnerID
	if raw := body["date"]; raw != nil {
		in.Date = jsin.Trim(jsin.Text(raw))
	}
	if in.Date == "" { // 個人帳本也用帳本的時區，不是使用者的時區
		if in.Date, err = usertime.Today(h.d.Now(), scope.Timezone); err != nil {
			return nil, err
		}
	}
	if !usertime.ValidDate(in.Date) {
		return nil, invalid("date", "日期格式無效")
	}
	original := body["originalAmount"]
	if original == nil {
		original = body["amount"]
	}
	if in.OriginalAmount = jsin.Number(original); math.IsInf(in.OriginalAmount, 0) || !(in.OriginalAmount > 0) {
		return nil, invalid("amount", "金額必須大於 0")
	}

	var out createdTransaction
	queued := 0
	err = h.inTx(ctx, func(tx pgx.Tx) error {
		if err := transactions.Lock(ctx, tx, in.OwnerID); err != nil {
			return err
		}
		if err := h.price(ctx, tx, &in, body); err != nil {
			return err
		}
		created, err := transactions.InsertIncomeExpense(ctx, tx, h.d.NowMS(), in)
		if err != nil {
			return writeFailed(err)
		}
		out = createdTransaction{
			created.ID, in.Type, in.TWD, in.Currency, in.Date, presence(&in.CategoryID), presence(&in.AccountID), in.Note, in.ExcludeFromStats,
		}
		queued, err = webhooks.EmitTransactionEvent(ctx, tx, in.OwnerID, webhooks.TransactionCreated, webhooks.TransactionEventRow{
			ID: out.ID, Type: out.Type, Amount: out.Amount, Currency: &out.Currency, Date: out.Date,
			AccountID: out.AccountID, CategoryID: out.CategoryID, Note: out.Note,
		}, h.d.NowMS())
		return err
	})
	if err != nil {
		return nil, err
	}
	h.deliver(queued)
	return apitoken.JSON(http.StatusCreated, map[string]createdTransaction{"transaction": out})
}

// price 依 Node 的順序換算金額、檢查分類與帳戶，再計算手續費。要先上鎖才呼叫。
func (h handlers) price(ctx context.Context, tx pgx.Tx, in *transactions.IncomeExpenseInput, body jsin.Body) error {
	rate := ""
	if v := body["fxRate"]; v != nil {
		rate = jsin.Text(v)
	}
	c, err := rates.Convert(ctx, tx, in.OwnerID, in.OriginalAmount, cmp.Or(truthy(body["currency"]), "TWD"), rate)
	if bad, ok := errors.AsType[rates.InputError](err); ok {
		return invalid("", bad.Error())
	}
	if err != nil {
		return err
	}
	if err := checkPlaces(ctx, tx, *in); err != nil {
		return err
	}
	in.FXFee, err = accounts.OverseasFee(ctx, tx, in.OwnerID, accounts.FeeInput{
		AccountID: in.AccountID, Currency: c.Currency, TWDBase: c.TWD, Client: body["fxFee"],
	})
	if err != nil {
		return err
	}
	amount, err := new(apd.Decimal).SetFloat64(money.Round2(c.OriginalAmount))
	if err != nil {
		return err
	}
	parsed, err := money.ParseDecimal(c.FxRate)
	if err != nil {
		return err
	}
	total, err := money.ToTWD(amount, parsed, new(apd.Decimal))
	if err != nil {
		return err
	}
	in.Currency, in.FXRate = c.Currency, c.FxRate
	in.TWD, err = total.Float64()
	return err
}

// checkPlaces 確認分類與帳戶屬於這本帳本，否則報表會出現別人的分類名稱。
// 和 Node 相同，新增時不檢查分類是收入還是支出，修改時才檢查。
func checkPlaces(ctx context.Context, tx pgx.Tx, in transactions.IncomeExpenseInput) error {
	q := dbq.New(tx)
	if in.CategoryID != "" {
		category, err := q.TransactionsCategory(ctx, dbq.TransactionsCategoryParams{ID: in.CategoryID, UserID: in.OwnerID})
		switch {
		case errors.Is(err, pgx.ErrNoRows):
			return invalid("categoryId", "分類不存在或無權限")
		case err != nil:
			return err
		case category.ParentID == "":
			return invalid("categoryId", "交易必須指派至子分類，不能直接掛在父分類底下")
		}
	}
	if in.AccountID != "" {
		account, err := q.APIV1TransactionAccount(ctx, dbq.APIV1TransactionAccountParams{ID: in.AccountID, UserID: in.OwnerID})
		switch {
		case errors.Is(err, pgx.ErrNoRows):
			return invalid("accountId", "帳戶不存在或無權限")
		case err != nil:
			return err
		case in.Type == "expense" && account.IsCard && account.Disabled:
			return apitoken.Reject(http.StatusConflict, "CreditCardDisabled", transactions.ErrCardDisabled.Error())
		}
	}
	return nil
}

// writeFailed 對應新增失敗時的 400，例如備註含有資料庫不能存的 \u0000。Node 會送出資料庫的原文，這裡換成固定的訊息。
// 只包含資料本身的問題，死結與斷線要原樣傳回，才會重試或回報 503。
func writeFailed(err error) error {
	if pg, ok := errors.AsType[*pgconn.PgError](err); ok && (strings.HasPrefix(pg.Code, "22") || strings.HasPrefix(pg.Code, "23")) {
		return apitoken.Reject(http.StatusBadRequest, "WriteFailed", "資料含有無法儲存的內容")
	}
	return err
}

// deliver 在交易提交之後才呼叫，否則投遞時讀不到剛寫入的事件。
func (h handlers) deliver(queued int) {
	if queued > 0 {
		webhooks.From(h.d).TriggerDelivery()
	}
}

// checkPatch 對應 validatePatchFieldTypes，只檢查型別，內容由 transactions.Update 檢查。
func checkPatch(body jsin.Body) error {
	for _, field := range []string{"type", "currency", "date", "categoryId", "accountId", "note"} {
		if _, text := body[field].(string); !text && body[field] != nil {
			return invalid(field, field+" 格式無效")
		}
	}
	for _, field := range []string{"amount", "originalAmount", "fxRate", "fxFee", "expectedUpdatedAt"} {
		if !numeric(body[field]) {
			return invalid(field, field+" 格式無效")
		}
	}
	if _, isBool := body["excludeFromStats"].(bool); !isBool && body["excludeFromStats"] != nil {
		return invalid("excludeFromStats", "excludeFromStats 必須為布林值")
	}
	if raw := body["tagIds"]; raw != nil {
		list, isList := raw.([]any)
		for _, id := range list {
			_, text := id.(string)
			isList = isList && text
		}
		if !isList {
			return invalid("tagIds", "tagIds 必須為字串陣列")
		}
	}
	return nil
}

// numeric 接受數字、文字與沒有送。
func numeric(v any) bool {
	switch v.(type) {
	case nil, float64, string:
		return true
	}
	return false
}

// updateTransaction 和站內 PATCH 一樣是整份覆寫，沒送的分類、帳戶與備註會被清掉。
func (h handlers) updateTransaction(r *http.Request, token apitoken.Token) (*httpapi.Response, error) {
	ctx := r.Context()
	body, err := apitoken.ReadBody(r)
	if err != nil {
		return nil, err
	}
	if err := checkPatch(body); err != nil {
		return nil, err
	}
	scope, err := h.tokens.Ledger(r, token, body, true)
	if err != nil {
		return nil, err
	}
	var updated transactions.Updated
	err = h.inTx(ctx, func(tx pgx.Tx) (err error) {
		if err := transactions.Lock(ctx, tx, scope.OwnerID); err != nil {
			return err
		}
		updated, err = transactions.Update(ctx, tx, h.d, transactions.UpdateInput{
			OwnerID: scope.OwnerID, TxID: r.PathValue("id"), Body: body, IncomeExpenseOnly: true,
		})
		return err
	})
	if err != nil {
		return nil, err
	}
	updated.AfterCommit()
	return ok(struct {
		Transaction transactions.Summary `json:"transaction"`
		FXFee       float64              `json:"fxFee"`
	}{updated.Transaction, updated.FXFee})
}

func (h handlers) deleteTransaction(r *http.Request, token apitoken.Token) (*httpapi.Response, error) {
	ctx, id := r.Context(), r.PathValue("id")
	body, err := apitoken.ReadBody(r)
	if err != nil {
		return nil, err
	}
	expected := body["expectedUpdatedAt"]
	if !numeric(expected) {
		return nil, invalid("expectedUpdatedAt", "expectedUpdatedAt 格式無效")
	}
	scope, err := h.tokens.Ledger(r, token, body, true)
	if err != nil {
		return nil, err
	}
	// 有些 HTTP 用戶端不方便在 DELETE 帶本文，所以也接受網址參數。
	if values := apitoken.QueryValues(r, "expectedUpdatedAt"); expected == nil && len(values) > 0 {
		expected = values[0]
	}
	var deleted transactions.Deleted
	err = h.inTx(ctx, func(tx pgx.Tx) (err error) {
		if err := transactions.Lock(ctx, tx, scope.OwnerID); err != nil {
			return err
		}
		deleted, err = transactions.Delete(ctx, tx, h.d, transactions.DeleteInput{
			OwnerID: scope.OwnerID, TxID: id, ExpectedUpdatedAt: expected, IncomeExpenseOnly: true,
		})
		return err
	})
	if err != nil {
		return nil, err
	}
	deleted.AfterCommit()
	return ok(struct {
		OK bool   `json:"ok"`
		ID string `json:"id"`
	}{true, id})
}

// truthy 對應 value ? String(value) : ""。
func truthy(v any) string {
	if !jsin.Truthy(v) {
		return ""
	}
	return jsin.Text(v)
}
