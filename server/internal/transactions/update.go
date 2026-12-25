package transactions

import (
	"cmp"
	"context"
	"errors"
	"math"
	"net/http"
	"slices"
	"strconv"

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
	next, err := parseChange(ctx, tx, in, old)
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
	var after []func()
	if isTransfer(old.Type) {
		after, err = syncPeer(ctx, tx, d, in, old, next, now)
	} else {
		after, err = syncFee(ctx, tx, d, in, deText(old.LinkedID), next, now)
	}
	if err != nil {
		return Updated{}, err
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
		after: append(after, notify),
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
	kind, _ := in.Body["type"].(string)
	switch {
	case isTransfer(old.Type) && in.Body["type"] != nil && kind != old.Type:
		return reject(http.StatusUnprocessableEntity, "TransferImmutable", "轉帳交易僅能整對刪除，無法逐筆變更類型（請改用刪除後重建）")
	case !in.IncomeExpenseOnly && !isTransfer(old.Type) && isTransfer(kind): // 只有一半的轉帳會讓總資產憑空增減
		return reject(http.StatusUnprocessableEntity, "TransferImmutable", "收入與支出不能直接改成轉帳，請刪除後改用轉帳功能新增")
	}
	return nil
}

// change 是檢查過的新內容。
type change struct {
	kind, date, categoryID, accountID, note string
	exclude                                 bool
	money                                   rates.Conversion
	twd, fee                                float64
	kept                                    bool // 轉帳的金額、幣別與匯率都沒有改
}

func parseChange(ctx context.Context, tx pgx.Tx, in UpdateInput, old *dbq.Transaction) (change, error) {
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
	if isTransfer(c.kind) {
		c.categoryID = "" // 轉帳沒有分類。舊版的批次修改會寫入，匯出再匯入時會對不上
		if c.accountID == "" && deText(old.AccountID) != "" {
			return change{}, invalid("accountId", msgTransferAccount)
		}
	}
	current := "" // 信用卡停用之後，原本就在那張卡的消費仍然可以改
	if old.Type == "expense" {
		current = deText(old.AccountID)
	}
	if err := checkPlaces(ctx, tx, in.OwnerID, c.kind, c.categoryID, c.accountID, current, in.IncomeExpenseOnly, invalid); err != nil {
		return change{}, err
	}
	var err error
	c.money, c.twd, c.fee, err = price(ctx, tx, in.OwnerID, c.accountID, body, func(message string) error { return invalid("", message) })
	if err == nil && isTransfer(old.Type) && sameMoney(old, body, c.money) {
		c.kept, c.twd = true, old.Amount
		c.money = rates.Conversion{Currency: c.money.Currency, OriginalAmount: original(old), FxRate: cmp.Or(deText(old.FxRate), "1")}
	}
	if err == nil && feeStays(old, body, c) {
		c.fee, err = currentFee(ctx, tx, in.OwnerID, old)
	}
	return c, err
}

// feeStays 代表這次沒有送手續費，算手續費的條件也都沒有改，原本的手續費要留著。
// 舊版 App 讀不到手續費那一筆，改備註時不會帶上它；重新計算會蓋掉使用者自己填的金額，包括 0。
// 送 null 或空字串代表要重新計算。
func feeStays(old *dbq.Transaction, body jsin.Body, c change) bool {
	_, sent := body["fxFee"]
	return !sent && old.Type == "expense" && c.kind == "expense" && c.accountID == deText(old.AccountID) &&
		sameMoney(old, body, c.money) && jsin.Number(c.money.FxRate) == jsin.Number(cmp.Or(deText(old.FxRate), "1"))
}

// currentFee 是這筆支出目前的手續費。舊資料可能存在原交易的 fx_fee，沒有另外一筆。
func currentFee(ctx context.Context, tx pgx.Tx, ownerID string, old *dbq.Transaction) (float64, error) {
	if id := deText(old.LinkedID); id != "" {
		fee, err := dbq.New(tx).TransactionsGet(ctx, dbq.TransactionsGetParams{ID: id, UserID: ownerID})
		if err == nil && deInt(fee.IsFxFee) == 1 {
			return fee.Amount, nil
		}
		if err != nil && !errors.Is(err, pgx.ErrNoRows) {
			return 0, err
		}
	}
	if old.FxFee == nil {
		return 0, nil
	}
	return money.JSRound(*old.FxFee), nil
}

// original 是這筆交易的原幣金額，舊資料沒有寫時就是台幣金額。
func original(t *dbq.Transaction) float64 {
	if t.OriginalAmount != nil && *t.OriginalAmount > 0 {
		return *t.OriginalAmount
	}
	return t.Amount
}

// sameMoney 代表這次沒有改到轉帳的金額，沒有送匯率也算沒有改。
// 還款存的台幣有兩位小數，修改時算出來的是整數，所以不能比對台幣。
func sameMoney(old *dbq.Transaction, body jsin.Body, m rates.Conversion) bool {
	if m.Currency != money.NormalizeCurrency(deText(old.Currency)) || math.Abs(m.OriginalAmount-original(old)) >= 0.005 {
		return false
	}
	return m.Currency == "TWD" || body["fxRate"] == nil || jsin.Number(m.FxRate) == jsin.Number(deText(old.FxRate))
}

const msgTransferAccount = "轉帳的兩筆都要有帳戶，請選擇帳戶"

// checkPlaces 檢查分類與帳戶。新增和修改的檢查相同，只有錯誤的格式不同，由 bad 決定。
// current 是這筆支出目前的帳戶，留在原地時不檢查信用卡是否停用。
func checkPlaces(ctx context.Context, tx pgx.Tx, ownerID, kind, categoryID, accountID, current string, sameType bool, bad func(field, message string) error) error {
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
		case kind == "expense" && account.IsCard && account.Disabled && accountID != current:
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
	twd, err = money.TWD(money.Round2(c.OriginalAmount), c.FxRate)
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

// syncPeer 讓轉帳的另一筆跟著改，回傳提交後要做的工作。
// 兩筆的日期或金額不同時，總資產會憑空增減，匯出之後也不能再配對。
func syncPeer(ctx context.Context, tx pgx.Tx, d *core.Deps, in UpdateInput, old *dbq.Transaction, c change, nowMS int64) ([]func(), error) {
	q := dbq.New(tx)
	peer, err := q.TransactionsGet(ctx, dbq.TransactionsGetParams{ID: deText(old.LinkedID), UserID: in.OwnerID})
	if errors.Is(err, pgx.ErrNoRows) || err == nil && (!isTransfer(peer.Type) || deText(peer.LinkedID) != in.TxID) {
		return nil, nil // 舊版曾經清掉連結
	}
	if err != nil {
		return nil, err
	}
	if c.accountID != deText(old.AccountID) {
		if err := checkTransferAccounts(ctx, tx, in.OwnerID, c.accountID, deText(peer.AccountID)); err != nil {
			return nil, err
		}
	}
	paid, twd, err := peerMoney(ctx, tx, old, peer, c)
	if err != nil {
		return nil, err
	}
	if err := q.TransactionsSyncPeer(ctx, dbq.TransactionsSyncPeerParams{
		TwdAmount: twd, Currency: paid.Currency, OriginalAmount: paid.OriginalAmount, FxRate: paid.FxRate,
		Date: c.date, AccountID: c.accountID, NowMs: httpapi.NextVersion(nowMS, deInt(peer.UpdatedAt)), ID: peer.ID, UserID: in.OwnerID,
	}); err != nil {
		return nil, err
	}
	rows, err := eventRows(ctx, tx, in.OwnerID, []string{peer.ID})
	if err != nil {
		return nil, err
	}
	notify, err := emitAll(ctx, tx, d, in.OwnerID, webhooks.TransactionUpdated, rows)
	return []func(){notify}, err
}

// peerMoney 是轉帳另一筆跟著改的金額，幣別相同時兩筆一樣。
// 還款可以從台幣帳戶還美元卡，另一筆要保留自己的幣別與匯率，金額真的改變時才換算。
func peerMoney(ctx context.Context, tx pgx.Tx, old *dbq.Transaction, peer dbq.Transaction, c change) (rates.Conversion, float64, error) {
	own := money.NormalizeCurrency(deText(peer.Currency))
	if own == c.money.Currency || own == money.NormalizeCurrency(deText(old.Currency)) {
		return c.money, c.twd, nil
	}
	paid := rates.Conversion{Currency: own, OriginalAmount: original(&peer), FxRate: deText(peer.FxRate)}
	if c.kept {
		return paid, peer.Amount, nil
	}
	// 舊資料可能沒有匯率，用原本的台幣與原幣算出來，不能把台幣金額直接當成外幣。
	if rate := jsin.Number(paid.FxRate); !(rate > 0) || math.IsInf(rate, 0) {
		rate = peer.Amount / paid.OriginalAmount
		if own == "TWD" {
			rate = 1
		} else if !(rate > 0) || math.IsInf(rate, 0) || peer.OriginalAmount == nil {
			return paid, 0, invalid("amount", "另一筆轉帳沒有匯率，無法換算金額。請刪除後重新建立")
		}
		paid.FxRate = strconv.FormatFloat(rate, 'f', -1, 64)
	}
	amount, err := money.FromTWD(c.twd, paid.FxRate)
	if err != nil {
		return paid, 0, err
	}
	paid, err = rates.Convert(ctx, tx, old.UserID, amount, own, paid.FxRate) // 和建立還款時相同，台幣留兩位小數
	if bad, ok := errors.AsType[rates.InputError](err); ok {
		err = invalid("amount", bad.Error())
	}
	return paid, paid.TWD, err
}

// checkTransferAccounts 檢查轉帳的兩個帳戶，規則和新增轉帳相同。沒有指定或已經刪除的不檢查。
func checkTransferAccounts(ctx context.Context, tx pgx.Tx, ownerID, accountID, peerID string) error {
	if accountID == "" || peerID == "" {
		return nil
	}
	if accountID == peerID {
		return httpapi.Reject(http.StatusBadRequest, "轉出與轉入帳戶不可相同")
	}
	var currencies []string
	for _, id := range []string{accountID, peerID} {
		a, err := dbq.New(tx).TransactionsAccount(ctx, dbq.TransactionsAccountParams{ID: id, UserID: ownerID})
		if errors.Is(err, pgx.ErrNoRows) {
			return nil
		}
		if err != nil {
			return err
		}
		currencies = append(currencies, money.NormalizeCurrency(a.Currency))
	}
	if currencies[0] != currencies[1] {
		return reject(http.StatusUnprocessableEntity, "CrossCurrencyTransfer", "轉帳的兩個帳戶幣別要相同，跨幣別請分開記一筆支出和一筆收入")
	}
	return nil
}

// syncFee 讓手續費交易跟著原交易新增、修改或刪除，回傳提交後要做的工作。
func syncFee(ctx context.Context, tx pgx.Tx, d *core.Deps, in UpdateInput, feeID string, c change, nowMS int64) ([]func(), error) {
	q := dbq.New(tx)
	if c.kind == "expense" && c.fee > 0 {
		if feeID != "" {
			return nil, q.TransactionsUpdateFee(ctx, dbq.TransactionsUpdateFeeParams{
				Fee: c.fee, Date: c.date, CategoryID: optional(c.categoryID), AccountID: optional(c.accountID),
				ExcludeFromStats: flag(c.exclude), NowMs: nowMS, ID: feeID, UserID: in.OwnerID,
			})
		}
		feeID, err := InsertFee(ctx, tx, d.NowMS(), FeeInput{ // 新的一筆用現在的時間，不是原交易遞增後的版本
			OwnerID: in.OwnerID, MainID: in.TxID, Amount: c.fee, Date: c.date, CategoryID: c.categoryID,
			AccountID: c.accountID, ExcludeFromStats: c.exclude,
		})
		if err != nil {
			return nil, err
		}
		return nil, q.TransactionsLink(ctx, dbq.TransactionsLinkParams{LinkedID: feeID, ID: in.TxID, UserID: in.OwnerID})
	}
	if feeID == "" {
		return nil, nil
	}
	var removed Deleted
	fee, err := q.TransactionsGet(ctx, dbq.TransactionsGetParams{ID: feeID, UserID: in.OwnerID})
	if err == nil && deInt(fee.IsFxFee) == 1 {
		removed, err = DeleteCascade(ctx, tx, d, in.OwnerID, []string{feeID}) // 手續費那一筆也可以附加照片，要一起刪除
	}
	if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		return nil, err
	}
	return removed.after, q.TransactionsLink(ctx, dbq.TransactionsLinkParams{ID: in.TxID, UserID: in.OwnerID})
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
