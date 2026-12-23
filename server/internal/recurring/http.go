package recurring

import (
	"cmp"
	"context"
	"errors"
	"net/http"
	"slices"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/accounts"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/rates"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// bodyLimit 是請求內容的上限。備註沒有長度限制，所以留得比較寬。
const bodyLimit = 1 << 20

// SuggestionActive 回答 signature 的固定收支建議現在是否仍會顯示。
type SuggestionActive func(ctx context.Context, db dbq.DBTX, id auth.Identity, now time.Time, signature string) (bool, error)

type handlers struct {
	d          *core.Deps
	suggestion SuggestionActive
}

// Register 登記固定收支的清單、新增、修改、刪除、啟用停用與立即處理，並接上自動補記。
//
// smartassist 匯入這個套件，所以核對建議的函式由 routes 傳進來。
func Register(rt *httpapi.Router, d *core.Deps, suggestion SuggestionActive) {
	h := handlers{d, suggestion}
	const group, one = "recurring", "/api/recurring/{id}"
	rt.API(group, "GET /api/recurring", d.Access.User(h.list))
	rt.API(group, "POST /api/recurring", d.Access.LedgerWrite(h.create))
	rt.API(group, "PUT "+one, d.Access.LedgerWrite(h.update))
	rt.API(group, "DELETE "+one, d.Access.LedgerWrite(h.remove))
	rt.API(group, "PATCH "+one+"/toggle", d.Access.LedgerWrite(h.toggle))
	rt.API(group, "POST "+one+"/toggle", d.Access.LedgerWrite(h.toggle)) // 已經上架的 App 用 POST 切換
	rt.API(group, "POST /api/recurring/process", d.Access.LedgerWrite(h.process))
	if d.Access != nil { // 只核對路由清單的測試沒有權限入口
		// 是否由 Go 執行由 ledger 用 config.GoRuns 判斷。
		jobs := d.Ledger.Recurring(h.forUser, h.inTx)
		d.Access.Hooks.PersonalRecurring, d.Access.Hooks.LedgerRecurring = jobs.Personal, jobs.Ledger
	}
}

type apiError struct {
	Error string `json:"error"`
	Code  string `json:"code"`
	Field string `json:"field,omitzero"`
}

func invalid(field, message string) error {
	return httpapi.RejectBody(http.StatusBadRequest, apiError{message, "ValidationError", field})
}

func (h handlers) list(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	out, err := List(r.Context(), h.d.Store.Pool, id.OwnerID)
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, out)
}

// plan 是檢查過的輸入。
type plan struct {
	frequency, categoryID, accountID, start, note string

	amount, fee float64 // 台幣整數
	converted   rates.Conversion
}

// schedule 檢查週期、分類、帳戶與起始日，順序和 Node 相同。
func schedule(ctx context.Context, tx pgx.Tx, ownerID string, body jsin.Body) (plan, error) {
	p := plan{categoryID: truthy(body["categoryId"]), accountID: truthy(body["accountId"]), note: truthy(body["note"])}
	p.frequency, _ = body["frequency"].(string)
	if !slices.Contains([]string{"daily", "weekly", "monthly", "yearly"}, p.frequency) {
		return p, invalid("frequency", "週期無效（需為 daily / weekly / monthly / yearly）")
	}
	found, err := dbq.New(tx).RecurringPlaces(ctx, dbq.RecurringPlacesParams{CategoryID: p.categoryID, AccountID: p.accountID, UserID: ownerID})
	switch {
	case err != nil:
		return p, err
	case !found.Category:
		return p, invalid("categoryId", "分類不存在或無權限")
	case !found.Account:
		return p, invalid("accountId", "帳戶不存在或無權限")
	}
	if p.start = usertime.NormalizeDate(truthy(body["startDate"])); p.start == "" {
		return p, invalid("startDate", "起始日期格式無效")
	}
	return p, nil
}

// price 換算台幣並計算手續費。手續費不含在金額裡，入帳時另存一筆。
func (p *plan) price(ctx context.Context, tx pgx.Tx, ownerID string, body jsin.Body) error {
	rate := ""
	if body["fxRate"] != nil {
		rate = jsin.Text(body["fxRate"]) // 0 要視為無效的匯率，不是沒有填
	}
	var err error
	p.converted, err = rates.Convert(ctx, tx, ownerID, jsin.Number(body["amount"]), truthy(body["currency"]), rate)
	if message, ok := errors.AsType[rates.InputError](err); ok {
		return invalid("amount", cmp.Or(message.Error(), "金額無效"))
	}
	if err != nil {
		return err
	}
	if p.amount = money.JSRound(p.converted.TWD); !(p.amount >= 1) {
		return invalid("amount", "金額必須為正整數（本幣）")
	}
	p.fee, err = accounts.OverseasFee(ctx, tx, ownerID, accounts.FeeInput{
		AccountID: p.accountID, Currency: p.converted.Currency, TWDBase: p.amount, Client: body["fxFee"],
	})
	return err
}

func (h handlers) create(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ctx, body, recurringID := r.Context(), jsin.Read(r.Body, bodyLimit), ids.New()
	err := h.locked(ctx, id, func(tx pgx.Tx) error {
		kind, _ := body["type"].(string)
		if kind != "income" && kind != "expense" {
			return invalid("type", "類型無效（需為 income 或 expense）")
		}
		p, err := schedule(ctx, tx, id.OwnerID, body)
		if err != nil {
			return err
		}
		if err := h.checkSuggestion(ctx, tx, id, body, p.start); err != nil {
			return err
		}
		if err := p.price(ctx, tx, id.OwnerID, body); err != nil {
			return err
		}
		return dbq.New(tx).RecurringInsert(ctx, dbq.RecurringInsertParams{
			ID: recurringID, UserID: id.OwnerID, Type: kind, Amount: p.amount, Currency: p.converted.Currency, FxRate: p.converted.FxRate,
			CategoryID: presence(&p.categoryID), AccountID: presence(&p.accountID), Frequency: p.frequency, StartDate: p.start,
			Note: p.note, FxFee: p.fee, ExcludeFromStats: flag(excluded(body, false)), NowMs: h.d.NowMS(),
		})
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, struct {
		ID string `json:"id"`
	}{recurringID})
}

// checkSuggestion 重新核對由建議帶入的內容，畫面可能停留到建議過期之後才送出。
func (h handlers) checkSuggestion(ctx context.Context, tx pgx.Tx, id auth.Identity, body jsin.Body, start string) error {
	signature := jsin.Trim(truthy(body["smartSuggestionSignature"]))
	if signature == "" {
		return nil
	}
	now := h.d.Now()
	active, err := h.suggestion(ctx, tx, id, now, signature)
	if err != nil {
		return err
	}
	today, err := usertime.Today(now, cmp.Or(id.Timezone, usertime.Taipei))
	if err != nil {
		return err
	}
	if !active || start < today {
		return httpapi.RejectBody(http.StatusConflict, apiError{Error: "此固定收支建議已過期，請重新整理建議後再儲存", Code: "RecurringSuggestionExpired"})
	}
	return nil
}

func (h handlers) update(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ctx, body := r.Context(), jsin.Read(r.Body, bodyLimit)
	// 畫面用這兩個值代表原本的分類或帳戶已經刪除。
	if body["categoryId"] == "__deleted_category__" {
		return nil, invalid("categoryId", "請先選擇有效分類")
	}
	if body["accountId"] == "__deleted_account__" {
		return nil, invalid("accountId", "請先選擇有效帳戶")
	}
	err := h.locked(ctx, id, func(tx pgx.Tx) error {
		q := dbq.New(tx)
		old, err := q.RecurringGet(ctx, dbq.RecurringGetParams{ID: r.PathValue("id"), UserID: id.OwnerID})
		if errors.Is(err, pgx.ErrNoRows) {
			return httpapi.RejectBody(http.StatusNotFound, apiError{Error: "配方不存在或無權限", Code: "NotFound"})
		}
		if err != nil {
			return err
		}
		if kind := body["type"]; kind != nil {
			if text, ok := kind.(string); !ok || text != old.Type {
				return invalid("type", "類型欄位建立後不可變更，需變更請刪除後重建")
			}
		}
		p, err := schedule(ctx, tx, id.OwnerID, body)
		if err != nil {
			return err
		}
		if err := p.price(ctx, tx, id.OwnerID, body); err != nil {
			return err
		}
		last := old.LastGenerated
		if p.start != deref(old.StartDate) || p.frequency != old.Frequency {
			posted, err := q.RecurringLastPosted(ctx, dbq.RecurringLastPostedParams{UserID: id.OwnerID, ID: old.ID})
			if err != nil {
				return err
			}
			last = presence(new(reschedule(max(deref(old.LastGenerated), posted), p.frequency, p.start)))
		}
		return q.RecurringUpdate(ctx, dbq.RecurringUpdateParams{
			ID: old.ID, UserID: id.OwnerID, Amount: p.amount, Currency: p.converted.Currency, FxRate: p.converted.FxRate,
			CategoryID: presence(&p.categoryID), AccountID: presence(&p.accountID), Frequency: p.frequency, StartDate: p.start,
			Note: p.note, FxFee: p.fee, ExcludeFromStats: flag(excluded(body, deref(old.ExcludeFromStats) != 0)),
			LastGenerated: last, NowMs: h.d.NowMS(),
		})
	})
	return done(err)
}

// remove 刪除不存在的項目也回 200，和 Node 相同。
func (h handlers) remove(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	return done(h.locked(r.Context(), id, func(tx pgx.Tx) error {
		return dbq.New(tx).RecurringDelete(r.Context(), dbq.RecurringDeleteParams{ID: r.PathValue("id"), UserID: id.OwnerID})
	}))
}

func (h handlers) toggle(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	var active bool
	err := h.locked(r.Context(), id, func(tx pgx.Tx) error {
		q := dbq.New(tx)
		old, err := q.RecurringGet(r.Context(), dbq.RecurringGetParams{ID: r.PathValue("id"), UserID: id.OwnerID})
		if errors.Is(err, pgx.ErrNoRows) {
			return httpapi.Reject(http.StatusNotFound, "不存在")
		}
		if err != nil {
			return err
		}
		active = deref(old.IsActive) == 0
		progress := old.LastGenerated
		if active {
			if progress, err = h.resume(r.Context(), q, old, id); err != nil {
				return err
			}
		}
		return q.RecurringSetActive(r.Context(), dbq.RecurringSetActiveParams{
			ID: old.ID, UserID: id.OwnerID, IsActive: flag(active), LastGenerated: progress, NowMs: h.d.NowMS()})
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, struct {
		IsActive bool `json:"isActive"`
	}{active})
}

// resume 對應 resumeRecurring：恢復暫停的固定收支時的 last_generated，暫停期間不補記，今天這一期照常。
func (h handlers) resume(ctx context.Context, q *dbq.Queries, r dbq.Recurring, id auth.Identity) (*string, error) {
	today, err := usertime.Today(h.d.Now(), id.Timezone)
	if err != nil {
		return nil, err
	}
	next, last := deref(r.StartDate), deref(r.LastGenerated)
	if last == "" {
		if last, err = postedProgress(ctx, q, id.OwnerID, r.ID, r.Frequency, next); err != nil {
			return nil, err
		}
	}
	after := func(period string) string { return NextDate(period, r.Frequency, deref(r.StartDate)) }
	if last != "" {
		next = after(last)
	}
	return presence(new(cmp.Or(SkipBefore(today, next, after), last))), nil
}

// postedProgress 是 last_generated 空白時的進度。舊版在修改起始日時會清空它，
// 改用已經入帳的期數，才不會再入帳一次。
func postedProgress(ctx context.Context, q *dbq.Queries, ownerID, id, frequency, start string) (string, error) {
	posted, err := q.RecurringLastPosted(ctx, dbq.RecurringLastPostedParams{UserID: ownerID, ID: id})
	return reschedule(posted, frequency, start), err
}

// process 立即補記全部到期項目，做完才回應。不受 ASSETPILOT_GO_JOBS 影響。
func (h handlers) process(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	timezone, err := dbq.New(h.d.Store.Pool).RecurringTimezone(r.Context(), id.OwnerID)
	generated := 0
	if err == nil {
		generated, err = h.catchUp(r.Context(), id.OwnerID, timezone, 0)
	}
	if err != nil {
		if store.IsUnavailable(err) {
			return nil, err
		}
		h.d.Log.Error("立即處理固定收支失敗", "err", err)
		return nil, httpapi.Reject(http.StatusInternalServerError, "產生流程失敗")
	}
	return httpapi.JSON(http.StatusOK, struct {
		Generated int `json:"generated"`
	}{generated})
}

// locked 讓同一個擁有者的修改與入帳排隊。這幾支 API 不寫交易，所以不必拿交易鎖。
func (h handlers) locked(ctx context.Context, id auth.Identity, fn func(pgx.Tx) error) error {
	return h.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		if err := store.LockOwner(ctx, tx, "recurring", id.OwnerID); err != nil {
			return err
		}
		return fn(tx)
	})
}

func done(err error) (*httpapi.Response, error) {
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, struct {
		OK bool `json:"ok"`
	}{true})
}

// excluded 對應 resolveExcludeFromStats，兩個欄位都沒送時用 fallback。
func excluded(body jsin.Body, fallback bool) bool {
	if v := body["excludeFromStats"]; v != nil {
		return jsin.Truthy(v)
	}
	if v := body["includeInStats"]; v != nil {
		return !jsin.Truthy(v)
	}
	return fallback
}

func flag(on bool) int64 {
	if on {
		return 1
	}
	return 0
}

// truthy 對應 v || ""，再轉成文字。
func truthy(v any) string {
	if !jsin.Truthy(v) {
		return ""
	}
	return jsin.Text(v)
}
