package apiv1

import (
	"context"
	"errors"
	"net/http"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/smartassist"
	"github.com/es94111/AssetPilot/server/internal/tags"
	"github.com/es94111/AssetPilot/server/internal/textx"
	"github.com/es94111/AssetPilot/server/internal/transactions"
	"github.com/es94111/AssetPilot/server/internal/usertime"
	"github.com/es94111/AssetPilot/server/internal/webhooks"
)

type categorized struct {
	ID         string `json:"id"`
	CategoryID string `json:"categoryId"`
	UpdatedAt  int64  `json:"updatedAt"`
}

// setCategory 只改分類，不動其他欄位。expectedCategoryId 是用戶端看到的原分類，
// 不同時拒絕，才不會蓋掉使用者剛改好的分類。重送同一個請求仍會成功。
func (h handlers) setCategory(r *http.Request, token apitoken.Token) (*httpapi.Response, error) {
	body, err := apitoken.ReadBody(r)
	if err != nil {
		return nil, err
	}
	next, _ := body["categoryId"].(string)
	if next = jsin.Trim(next); next == "" {
		return nil, invalid("categoryId", "請提供子分類")
	}
	expected, _ := body["expectedCategoryId"].(string)
	expected = jsin.Trim(expected)
	if raw, sent := body["expectedCategoryId"]; !sent || raw != nil && expected == "" {
		return nil, invalid("expectedCategoryId", "請提供原分類 ID，無分類時傳入 null")
	}
	scope, err := h.tokens.Ledger(r, token, body, true)
	if err != nil {
		return nil, err
	}
	ctx, out, queued := r.Context(), categorized{ID: r.PathValue("id"), CategoryID: next}, 0
	err = h.inTx(ctx, func(tx pgx.Tx) (err error) {
		out.UpdatedAt, queued, err = h.changeCategory(ctx, tx, scope.OwnerID, out.ID, next, expected)
		return err
	})
	if err != nil {
		return nil, err
	}
	h.deliver(queued)
	return ok(map[string]categorized{"transaction": out})
}

// changeCategory 對應 setTransactionCategory，回傳更新時間與寫入的 Webhook 筆數。expected 是空字串代表沒有分類。
func (h handlers) changeCategory(ctx context.Context, tx pgx.Tx, ownerID, id, next, expected string) (updatedAt int64, queued int, err error) {
	if err := transactions.Lock(ctx, tx, ownerID); err != nil {
		return 0, 0, err
	}
	q := dbq.New(tx)
	rows, err := q.TransactionsLockPair(ctx, dbq.TransactionsLockPairParams{UserID: ownerID, ID: id})
	if err != nil {
		return 0, 0, err
	}
	var old *dbq.Transaction
	for i := range rows {
		if rows[i].ID == id && tags.Taggable(rows[i].Type) && deref(rows[i].IsFxFee) == 0 {
			old = &rows[i]
		}
	}
	if old == nil {
		return 0, 0, apitoken.Reject(http.StatusNotFound, "NotFound", "找不到可更新的交易")
	}
	_, err = q.APIV1LockCategory(ctx, dbq.APIV1LockCategoryParams{ID: next, UserID: ownerID, Type: old.Type})
	if errors.Is(err, pgx.ErrNoRows) {
		return 0, 0, invalid("categoryId", "分類必須是此帳本中與交易類型相同的子分類")
	}
	if err != nil {
		return 0, 0, err
	}
	if updatedAt = deref(old.UpdatedAt); deref(old.CategoryID) == next {
		return updatedAt, 0, nil
	}
	if deref(old.CategoryID) != expected {
		return 0, 0, apitoken.Reject(http.StatusConflict, "CategoryConflict", "交易分類已變更，請先核對目前的分類")
	}
	updatedAt = max(h.d.NowMS(), updatedAt+1) // 只增不減，樂觀鎖才不會失效
	err = q.APIV1SetCategory(ctx, dbq.APIV1SetCategoryParams{
		CategoryID: next, NowMs: updatedAt, UserID: ownerID, ID: id, LinkedID: deref(old.LinkedID),
	})
	if err != nil {
		return 0, 0, err
	}
	queued, err = webhooks.EmitTransactionEvent(ctx, tx, ownerID, webhooks.TransactionUpdated, webhooks.TransactionEventRow{
		ID: id, Type: old.Type, Amount: old.Amount, Currency: old.Currency, Date: old.Date,
		AccountID: old.AccountID, CategoryID: &next, Note: deref(old.Note),
	}, h.d.NowMS())
	return updatedAt, queued, err
}

const (
	maxSuggestions = 100
	maxKey         = 64
	maxMerchant    = 200
)

// parsePurchases 對應 parseItems，有任何一筆不合規則就整批拒絕。
func parsePurchases(raw any) ([]smartassist.BankItem, bool) {
	list, _ := raw.([]any)
	if len(list) == 0 || len(list) > maxSuggestions {
		return nil, false
	}
	seen := map[string]bool{}
	out := make([]smartassist.BankItem, len(list))
	for i, v := range list {
		fields, _ := v.(map[string]any)
		key, _ := fields["key"].(string)
		merchant, isText := fields["merchant"].(string)
		date, _ := fields["date"].(string)
		if jsin.Trim(key) == "" || textx.Len(key) > maxKey || seen[key] || !isText || textx.Len(merchant) > maxMerchant || !usertime.ValidDate(date) {
			return nil, false
		}
		seen[key] = true
		out[i] = smartassist.BankItem{Key: key, Merchant: merchant, Date: date}
	}
	return out, true
}

// suggestCategories 替匯入的銀行消費建議分類。只讀歷史紀錄，所以唯讀成員也能使用。
func (h handlers) suggestCategories(r *http.Request, token apitoken.Token) (*httpapi.Response, error) {
	// 第二個權限在扣完額度之後才檢查，和 Node 相同，所以不能一起交給 Guard。
	if !apitoken.HasScope(token.Scopes, apitoken.CategoriesRead) {
		return nil, apitoken.Reject(http.StatusForbidden, "InsufficientScope", "此 API Token 缺少必要權限範圍："+string(apitoken.CategoriesRead))
	}
	body, err := apitoken.ReadBody(r)
	if err != nil {
		return nil, err
	}
	items, valid := parsePurchases(body["items"])
	if !valid {
		return nil, invalid("items", "請提供 1 至 100 筆交易，填寫不重複的 key、商家與有效的消費日期")
	}
	scope, err := h.tokens.Ledger(r, token, body, false)
	if err != nil {
		return nil, err
	}
	out := struct {
		Enabled bool                     `json:"enabled"`
		Items   []smartassist.BankResult `json:"items"`
	}{}
	if out.Enabled, err = smartassist.Enabled(r.Context(), h.d.Store.Pool, token.UserID); err != nil {
		return nil, err
	}
	if out.Enabled {
		out.Items, err = smartassist.BankSuggestions(r.Context(), h.d.Store.Pool, scope.OwnerID, items)
		if err != nil {
			return nil, err
		}
	} else {
		out.Items = make([]smartassist.BankResult, len(items))
		for i, item := range items {
			out.Items[i].Key = item.Key
		}
	}
	return ok(out)
}
