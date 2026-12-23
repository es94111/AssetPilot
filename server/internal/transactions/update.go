package transactions

import (
	"cmp"
	"context"
	"errors"
	"math"
	"net/http"
	"slices"

	"github.com/cockroachdb/apd/v3"
	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/accounts"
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

// Update 對應 updateTransactionCore：整份覆寫一筆交易，並同步手續費、標籤與 Webhook。
//
// 不能修改時回傳 *httpapi.RejectError，狀態碼與內容和 Node 相同。站內 API 直接往外傳即可，
// 需要另加標頭的公開 API 可用 errors.As 取出 Response。
func Update(ctx context.Context, tx pgx.Tx, d *core.Deps, in UpdateInput) (Updated, error) {
	old, err := lockOne(ctx, tx, in.OwnerID, in.TxID)
	if err != nil {
		return Updated{}, err
	}
	if err := editable(old, in); err != nil {
		return Updated{}, err
	}
	next, err := parseChange(ctx, tx, in)
	if err != nil {
		return Updated{}, err
	}
	tagIDs, err := changedTags(ctx, tx, in, next.kind)
	if err != nil {
		return Updated{}, err
	}

	// 只增不減，同一毫秒內連續修改時樂觀鎖才不會失效。
	now := httpapi.NextVersion(d.NowMS(), deInt(old.UpdatedAt))
	aiModified, original := old.NoteAiModified, old.PreAiNote
	if next.note != deText(old.Note) {
		aiModified, original = 0, ""
	}
	err = dbq.New(tx).TransactionsUpdate(ctx, dbq.TransactionsUpdateParams{
		Type: next.kind, TwdAmount: next.twd, Currency: next.money.Currency, OriginalAmount: next.money.OriginalAmount,
		FxRate: next.money.FxRate, Date: next.date, CategoryID: optional(next.categoryID), AccountID: optional(next.accountID),
		Note: next.note, ExcludeFromStats: flag(next.exclude), NoteAiModified: aiModified, PreAiNote: original,
		NowMs: now, ID: in.TxID, UserID: in.OwnerID,
	})
	if err != nil {
		return Updated{}, err
	}
	// 轉帳的 linked_id 指向另一筆轉帳，不是手續費。Node 會清掉它，之後刪除時只會刪到其中一筆。
	if !isTransfer(old.Type) {
		if err := syncFee(ctx, tx, d, in, deText(old.LinkedID), next, now); err != nil {
			return Updated{}, err
		}
	}
	if !tags.Taggable(next.kind) {
		err = tags.DeleteLinks(ctx, tx, in.OwnerID, []string{in.TxID})
	} else if tagIDs != nil {
		_, err = tags.SetForTransaction(ctx, tx, in.OwnerID, in.TxID, tagIDs, now)
	}
	if err != nil {
		return Updated{}, err
	}
	notify, err := emit(ctx, tx, d, in.OwnerID, webhooks.TransactionUpdated, webhooks.TransactionEventRow{
		ID: in.TxID, Type: next.kind, Amount: next.twd, Currency: &next.money.Currency, Date: next.date,
		AccountID: optional(next.accountID), CategoryID: optional(next.categoryID), Note: next.note,
	})
	if err != nil {
		return Updated{}, err
	}
	return Updated{
		FXFee: next.fee,
		Transaction: Summary{
			ID: in.TxID, Type: next.kind, Amount: next.twd, OriginalAmount: next.money.OriginalAmount,
			Currency: next.money.Currency, Date: next.date, CategoryID: optional(next.categoryID),
			AccountID: optional(next.accountID), Note: next.note, ExcludeFromStats: next.exclude, UpdatedAt: now,
		},
		after: []func(){notify},
	}, nil
}

// editable 檢查這筆交易能不能改，順序和 Node 相同。
func editable(old *dbq.Transaction, in UpdateInput) error {
	if old == nil || in.IncomeExpenseOnly && !public(old) {
		if in.IncomeExpenseOnly {
			return errPublicMissing()
		}
		return reject(http.StatusNotFound, "NotFound", "資源不存在或無權限")
	}
	if block := FindEditBlock(old.IsFxFee); block != nil {
		return reject(block.Status, block.Code, block.Message)
	}
	if expected := first(in.Body, "expectedUpdatedAt", "expected_updated_at"); expected != nil {
		if err := httpapi.CheckVersion(deInt(old.UpdatedAt), expected); err != nil {
			return err
		}
	}
	if kind := in.Body["type"]; isTransfer(old.Type) && kind != nil && kind != old.Type {
		return reject(http.StatusUnprocessableEntity, "TransferImmutable", "轉帳交易僅能整對刪除，無法逐筆變更類型（請改用刪除後重建）")
	}
	return nil
}

// change 是檢查過的新內容。
type change struct {
	kind, date, categoryID, accountID, note string
	exclude                                 bool
	money                                   rates.Conversion
	twd, fee                                float64
}

func parseChange(ctx context.Context, tx pgx.Tx, in UpdateInput) (change, error) {
	body := in.Body
	for _, field := range []string{"categoryId", "accountId", "note"} {
		if v := body[field]; v != nil {
			if _, ok := v.(string); !ok {
				return change{}, invalid(field, field+" 格式無效")
			}
		}
	}
	c := change{
		date: usertime.NormalizeDate(jsin.Text(body["date"])), exclude: jsin.Truthy(body["excludeFromStats"]),
		categoryID: truthy(body["categoryId"]), accountID: truthy(body["accountId"]), note: truthy(body["note"]),
	}
	if c.date == "" {
		return change{}, invalid("date", "日期格式無效")
	}
	c.kind, _ = body["type"].(string)
	if in.IncomeExpenseOnly && !tags.Taggable(c.kind) {
		return change{}, invalid("type", "type 必須為 income 或 expense")
	}
	if !validType(c.kind) {
		return change{}, invalid("type", "交易類型無效")
	}
	if err := checkPlaces(ctx, tx, in.OwnerID, c.kind, c.categoryID, c.accountID, in.IncomeExpenseOnly, invalid); err != nil {
		return change{}, err
	}
	var err error
	c.money, c.twd, c.fee, err = price(ctx, tx, in.OwnerID, c.accountID, body, func(message string) error { return invalid("", message) })
	return c, err
}

// checkPlaces 檢查分類與帳戶。新增和修改的檢查相同，只有錯誤的格式不同，由 bad 決定。
func checkPlaces(ctx context.Context, tx pgx.Tx, ownerID, kind, categoryID, accountID string, sameType bool, bad func(field, message string) error) error {
	q := dbq.New(tx)
	if categoryID != "" {
		category, err := q.TransactionsCategory(ctx, dbq.TransactionsCategoryParams{ID: categoryID, UserID: ownerID})
		switch {
		case errors.Is(err, pgx.ErrNoRows):
			return bad("categoryId", "分類不存在或無權限")
		case err != nil:
			return err
		case category.ParentID == "":
			return bad("categoryId", "交易必須指派至子分類，不能直接掛在父分類底下")
		case sameType && category.Type != kind:
			return bad("categoryId", "分類類型必須與交易類型相同")
		}
	}
	if accountID != "" {
		account, err := q.TransactionsAccount(ctx, dbq.TransactionsAccountParams{ID: accountID, UserID: ownerID})
		switch {
		case errors.Is(err, pgx.ErrNoRows):
			return bad("accountId", "帳戶不存在或無權限")
		case err != nil:
			return err
		case kind == "expense" && account.IsCard && account.Disabled:
			return reject(http.StatusConflict, "CreditCardDisabled", ErrCardDisabled.Error())
		}
	}
	return nil
}

// price 換算台幣並計算手續費。twd 不含手續費，手續費另存一筆。badRate 決定匯率錯誤的格式。
func price(ctx context.Context, tx pgx.Tx, ownerID, accountID string, body jsin.Body, badRate func(string) error) (c rates.Conversion, twd, fee float64, err error) {
	original := jsin.Number(first(body, "originalAmount", "amount"))
	if math.IsInf(original, 0) || !(original > 0) {
		return c, 0, 0, invalid("amount", "金額必須大於 0")
	}
	rate := ""
	if v := body["fxRate"]; v != nil {
		rate = jsin.Text(v)
	}
	c, err = rates.Convert(ctx, tx, ownerID, original, cmp.Or(truthy(body["currency"]), "TWD"), rate)
	if bad, ok := errors.AsType[rates.InputError](err); ok {
		return c, 0, 0, badRate(bad.Error())
	}
	if err != nil {
		return c, 0, 0, err
	}
	fee, err = accounts.OverseasFee(ctx, tx, ownerID, accounts.FeeInput{
		AccountID: accountID, Currency: c.Currency, TWDBase: c.TWD, Client: body["fxFee"],
	})
	if err != nil {
		return c, 0, 0, err
	}
	amount, err := new(apd.Decimal).SetFloat64(money.Round2(c.OriginalAmount))
	if err != nil {
		return c, 0, 0, err
	}
	parsed, err := money.ParseDecimal(c.FxRate)
	if err != nil {
		return c, 0, 0, err
	}
	total, err := money.ToTWD(amount, parsed, new(apd.Decimal))
	if err != nil {
		return c, 0, 0, err
	}
	twd, err = total.Float64()
	return c, twd, fee, err
}

// changedTags 在寫入之前檢查標籤，nil 代表不變更。已經掛上的停用標籤可以保留，新加的必須啟用。
func changedTags(ctx context.Context, tx pgx.Tx, in UpdateInput, kind string) ([]string, error) {
	raw, ok := in.Body["tagIds"].([]any)
	if !ok {
		return nil, nil
	}
	wanted := tags.DedupeIDs(raw)
	if len(wanted) > tags.MaxPerTransaction {
		return nil, reject(http.StatusBadRequest, "TagLimitExceeded", "每筆交易最多 20 個標籤")
	}
	if len(wanted) > 0 && !tags.Taggable(kind) {
		return nil, errTagType()
	}
	current, err := tags.IDsForTransaction(ctx, tx, in.OwnerID, in.TxID)
	if err != nil {
		return nil, err
	}
	var added, kept []string
	for _, id := range wanted {
		if slices.Contains(current, id) {
			kept = append(kept, id)
		} else {
			added = append(added, id)
		}
	}
	if err := tags.AssertUsable(ctx, tx, in.OwnerID, added, true); err != nil {
		return nil, err
	}
	return wanted, tags.AssertUsable(ctx, tx, in.OwnerID, kept, false)
}

// syncFee 讓手續費交易跟著原交易新增、修改或刪除。
func syncFee(ctx context.Context, tx pgx.Tx, d *core.Deps, in UpdateInput, feeID string, c change, nowMS int64) error {
	q := dbq.New(tx)
	if c.kind == "expense" && c.fee > 0 {
		if feeID != "" {
			return q.TransactionsUpdateFee(ctx, dbq.TransactionsUpdateFeeParams{
				Fee: c.fee, Date: c.date, CategoryID: optional(c.categoryID), AccountID: optional(c.accountID),
				ExcludeFromStats: flag(c.exclude), NowMs: nowMS, ID: feeID, UserID: in.OwnerID,
			})
		}
		feeID, err := InsertFee(ctx, tx, d.NowMS(), FeeInput{ // 新的一筆用現在的時間，不是原交易遞增後的版本
			OwnerID: in.OwnerID, MainID: in.TxID, Amount: c.fee, Date: c.date, CategoryID: c.categoryID,
			AccountID: c.accountID, ExcludeFromStats: c.exclude,
		})
		if err != nil {
			return err
		}
		return q.TransactionsLink(ctx, dbq.TransactionsLinkParams{LinkedID: feeID, ID: in.TxID, UserID: in.OwnerID})
	}
	if feeID == "" {
		return nil
	}
	if err := q.TransactionsDeleteFee(ctx, dbq.TransactionsDeleteFeeParams{ID: feeID, UserID: in.OwnerID}); err != nil {
		return err
	}
	return q.TransactionsLink(ctx, dbq.TransactionsLinkParams{ID: in.TxID, UserID: in.OwnerID})
}

type apiError struct {
	Error string `json:"error"`
	Code  string `json:"code,omitzero"`
	Field string `json:"field,omitzero"`
}

func reject(status int, code, message string) error {
	return httpapi.RejectBody(status, apiError{Error: message, Code: code})
}

func invalid(field, message string) error {
	return httpapi.RejectBody(http.StatusBadRequest, apiError{Error: message, Code: "ValidationError", Field: field})
}

func errTagType() error {
	return reject(http.StatusUnprocessableEntity, "TagUnsupportedType", "標籤僅支援收入與支出交易")
}

func isTransfer(kind string) bool { return kind == "transfer_in" || kind == "transfer_out" }

func validType(kind string) bool { return tags.Taggable(kind) || isTransfer(kind) }

// first 對應 body.a ?? body.b。
func first(body jsin.Body, a, b string) any {
	if v := body[a]; v != nil {
		return v
	}
	return body[b]
}

// truthy 對應 value || ""，其他型別轉成文字。
func truthy(v any) string {
	if !jsin.Truthy(v) {
		return ""
	}
	return jsin.Text(v)
}
