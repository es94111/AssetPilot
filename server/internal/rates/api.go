package rates

import (
	"errors"
	"fmt"
	"maps"
	"math"
	"net/http"
	"slices"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/store"
)

const (
	// syncInterval 對應 FX_AUTO_SYNC_MIN_INTERVAL_MS，開啟自動更新時多久更新一次。
	syncInterval = 30 * time.Minute
	maxBody      = 10 << 20

	errCurrency = "幣別格式不正確（需為 3 碼英文字母）"
)

type handlers struct{ d *core.Deps }

// Register 登記匯率的讀寫、同步與設定，群組名稱 fx。
func Register(rt *httpapi.Router, d *core.Deps) {
	h := handlers{d}
	const base = " /api/exchange-rates"
	rt.API("fx", "GET"+base, d.Access.User(h.list))
	rt.API("fx", "PUT"+base, d.Access.LedgerWrite(h.replace))
	rt.API("fx", "POST"+base+"/refresh", d.Access.LedgerWrite(h.refresh))
	rt.API("fx", "PUT"+base+"/settings", d.Access.LedgerWrite(h.settings))
	rt.API("fx", "GET"+base+"/{currency}", d.Access.User(h.get))
	rt.API("fx", "PUT"+base+"/{currency}", d.Access.LedgerWrite(h.set))
	rt.API("fx", "DELETE"+base+"/{currency}", d.Access.LedgerWrite(h.remove))

	apitoken.BindLedger(rt, d, "PUT /api/exchange-rates/settings", h.settings, apitoken.RatesWrite)
	apitoken.BindLedger(rt, d, "POST /api/exchange-rates/refresh", h.refresh, apitoken.BatchWrite, apitoken.RatesWrite, apitoken.RatesRead)
	apitoken.BindLedger(rt, d, "PUT /api/exchange-rates", h.replace, apitoken.BatchWrite, apitoken.RatesWrite, apitoken.RatesRead)
	apitoken.BindLedger(rt, d, "GET /api/exchange-rates", h.stored, apitoken.RatesRead)
	apitoken.BindLedger(rt, d, "GET /api/exchange-rates/{currency}", h.get, apitoken.RatesRead)
	apitoken.BindLedger(rt, d, "PUT /api/exchange-rates/{currency}", h.set, apitoken.RatesWrite)
	apitoken.BindLedger(rt, d, "DELETE /api/exchange-rates/{currency}", h.remove, apitoken.RatesWrite)
}

type rateBody struct {
	Currency  string  `json:"currency"`
	RateToTWD float64 `json:"rateToTwd"`
}

type settingsBody struct {
	AutoUpdate   bool  `json:"autoUpdate"`
	LastSyncedAt int64 `json:"lastSyncedAt"`
	SharedLedger bool  `json:"sharedLedger,omitzero"`
}

type listBody struct {
	Rates     []rateBody   `json:"rates"`
	Settings  settingsBody `json:"settings"`
	UpdatedAt int64        `json:"updatedAt,omitzero"` // 只有手動同步的回應有這兩個欄位
	Message   string       `json:"message,omitzero"`
}

func shared(id auth.Identity) bool { return id.Ledger != nil && id.Ledger.Shared }

// loadSettings 讀取自動更新設定。這是個人設定，共用帳本一律是關閉。
func (h handlers) loadSettings(r *http.Request, id auth.Identity) (settingsBody, error) {
	if shared(id) {
		return settingsBody{SharedLedger: true}, nil
	}
	s, err := LoadSettings(r.Context(), h.d.Store.Pool, id.OwnerID)
	return settingsBody{AutoUpdate: s.AutoUpdate, LastSyncedAt: s.LastSyncedAt}, err
}

func (h handlers) respond(r *http.Request, id auth.Identity, body listBody) (*httpapi.Response, error) {
	m, err := Load(r.Context(), h.d.Store.Pool, id.OwnerID)
	if err != nil {
		return nil, err
	}
	if body.Settings, err = h.loadSettings(r, id); err != nil {
		return nil, err
	}
	for _, currency := range slices.Sorted(maps.Keys(m)) {
		body.Rates = append(body.Rates, rateBody{currency, m[currency]})
	}
	return httpapi.JSON(http.StatusOK, body)
}

// Token 唯讀查詢不觸發自動更新。
func (h handlers) stored(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	return h.respond(r, id, listBody{})
}

func (h handlers) list(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	settings, err := h.loadSettings(r, id)
	if err != nil {
		return nil, err
	}
	if settings.AutoUpdate && (settings.LastSyncedAt == 0 || h.d.NowMS()-settings.LastSyncedAt >= syncInterval.Milliseconds()) {
		if _, err := From(h.d).Sync(r.Context(), id.OwnerID, nil); err != nil {
			h.d.Log.Warn("匯率自動更新失敗", "err", err)
		}
	}
	return h.respond(r, id, listBody{})
}

// validRate 排除 0、負數、NaN 和過大的匯率。
func validRate(rate float64) bool { return rate > 0 && rate < 1_000_000 }

// numberField 對應 Number(body[name])，沒有這個欄位時是 NaN。
func numberField(body map[string]any, name string) float64 {
	if v, ok := body[name]; ok {
		return jsin.Number(v)
	}
	return math.NaN()
}

// replace 用送來的清單取代全部匯率，沒列出的幣別會刪除。
func (h handlers) replace(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	items, _ := jsin.Read(r.Body, maxBody)["rates"].([]any)
	if len(items) == 0 {
		return nil, httpapi.Reject(http.StatusBadRequest, "請提供匯率資料")
	}
	currencies, values := []string{"TWD"}, []string{"1"}
	seen := map[string]bool{"TWD": true} // 台幣固定是 1，自己送台幣也算重複
	for _, item := range items {
		if item == nil {
			return nil, errors.New("匯率清單含有 null") // Node 在這裡會丟出 TypeError
		}
		fields, _ := item.(map[string]any)
		currency := money.ParseCurrency(jsin.String(fields["currency"]))
		rate := numberField(fields, "rateToTwd")
		switch {
		case currency == "":
			return nil, httpapi.Reject(http.StatusBadRequest, errCurrency)
		case !money.ValidCurrency(currency):
			return nil, httpapi.RejectBody(http.StatusBadRequest, map[string]any{"error": "不是有效的 ISO 4217 幣別代碼", "currency": currency})
		case seen[currency]:
			return nil, httpapi.Reject(http.StatusBadRequest, "幣別重複："+currency)
		case !validRate(rate):
			return nil, httpapi.Reject(http.StatusBadRequest, currency+" 匯率格式不正確")
		}
		seen[currency] = true
		currencies, values = append(currencies, currency), append(values, string(store.JSNumber(rate)))
	}
	ctx, now := r.Context(), h.d.NowMS()
	if err := h.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		if err := store.LockOwner(ctx, tx, lockDomain, id.OwnerID); err != nil {
			return err
		}
		q := dbq.New(tx)
		if err := q.RatesUpsert(ctx, dbq.RatesUpsertParams{
			UserID: id.OwnerID, UpdatedAt: now, IsManual: 1, Currencies: currencies, Rates: values,
		}); err != nil {
			return err
		}
		return q.RatesDeleteOthers(ctx, dbq.RatesDeleteOthersParams{UserID: id.OwnerID, Keep: currencies})
	}); err != nil {
		return nil, err
	}
	return h.respond(r, id, listBody{})
}

func (h handlers) refresh(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	items, _ := jsin.Read(r.Body, maxBody)["currencies"].([]any)
	requested := make([]string, len(items))
	for i, v := range items {
		requested[i] = jsin.String(v)
	}
	synced, err := From(h.d).Sync(r.Context(), id.OwnerID, requested)
	if err != nil {
		return nil, err
	}
	message := fmt.Sprintf("已更新 %d 筆匯率", synced.Updated)
	if len(synced.Unsupported) > 0 {
		message += "；" + strings.Join(synced.Unsupported, "、") + " 因不被全球 API 支援而無法自動更新，可手動輸入匯率"
	}
	return h.respond(r, id, listBody{UpdatedAt: synced.At, Message: message})
}

func (h handlers) settings(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	if shared(id) {
		return nil, httpapi.Reject(http.StatusForbidden, "共享帳本不支援個人匯率自動更新設定")
	}
	var on int64
	if jsin.Truthy(jsin.Read(r.Body, maxBody)["autoUpdate"]) {
		on = 1
	}
	now := h.d.NowMS()
	// 只改這一個欄位，不需要先讀再寫，所以不必上鎖。
	if err := dbq.New(h.d.Store.Pool).RatesSetAutoUpdate(r.Context(), dbq.RatesSetAutoUpdateParams{
		UserID: id.OwnerID, AutoUpdate: &on, UpdatedAt: &now,
	}); err != nil {
		return nil, err
	}
	settings, err := h.loadSettings(r, id)
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, struct {
		Success  bool         `json:"success"`
		Settings settingsBody `json:"settings"`
	}{true, settings})
}

// pathCurrency 讀取網址裡的幣別，不分大小寫。
func pathCurrency(r *http.Request) (string, error) {
	code := r.PathValue("currency")
	if code == "refresh" || code == "settings" {
		// Next.js 認得這兩個固定路徑，不支援的方法回 405，不會當成幣別代碼。
		return "", &httpapi.RejectError{Response: httpapi.Empty(http.StatusMethodNotAllowed)}
	}
	currency := money.ParseCurrency(code)
	if currency == "" || !money.ValidCurrency(currency) {
		return "", httpapi.Reject(http.StatusBadRequest, errCurrency)
	}
	return currency, nil
}

func notFound() error {
	return httpapi.RejectBody(http.StatusNotFound, map[string]any{"error": "匯率不存在", "code": "NotFound"})
}

type detailBody struct {
	Currency  string   `json:"currency"`
	RateToTWD *float64 `json:"rateToTwd"` // 資料庫存了看不懂的內容時是 null
	UpdatedAt int64    `json:"updatedAt"`
	IsManual  bool     `json:"isManual"`
}

func (h handlers) get(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	currency, err := pathCurrency(r)
	if err != nil {
		return nil, err
	}
	if currency == "TWD" {
		return httpapi.JSON(http.StatusOK, detailBody{Currency: "TWD", RateToTWD: new(1.0), IsManual: true})
	}
	row, err := dbq.New(h.d.Store.Pool).RatesDetail(r.Context(), dbq.RatesDetailParams{UserID: id.OwnerID, Currency: currency})
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, notFound()
	}
	if err != nil {
		return nil, err
	}
	body := detailBody{Currency: row.Currency, IsManual: row.IsManual != nil && *row.IsManual != 0}
	if rate := jsin.Number(row.RateToTwd); !math.IsNaN(rate) && !math.IsInf(rate, 0) {
		body.RateToTWD = &rate
	}
	if row.UpdatedAt != nil {
		body.UpdatedAt = *row.UpdatedAt
	}
	return httpapi.JSON(http.StatusOK, body)
}

func (h handlers) set(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	currency, err := pathCurrency(r)
	if err != nil {
		return nil, err
	}
	rate := numberField(jsin.Read(r.Body, maxBody), "rateToTwd")
	if currency == "TWD" {
		return nil, httpapi.Reject(http.StatusBadRequest, "TWD 匯率固定為 1，不可修改")
	}
	if !validRate(rate) {
		return nil, httpapi.Reject(http.StatusBadRequest, currency+" 匯率格式不正確")
	}
	ctx, now := r.Context(), h.d.NowMS()
	if err := h.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		if err := store.LockOwner(ctx, tx, lockDomain, id.OwnerID); err != nil {
			return err
		}
		return dbq.New(tx).RatesUpsert(ctx, dbq.RatesUpsertParams{
			UserID: id.OwnerID, UpdatedAt: now, IsManual: 1, Currencies: []string{currency}, Rates: []string{string(store.JSNumber(rate))},
		})
	}); err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, detailBody{currency, &rate, now, true})
}

func (h handlers) remove(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	currency, err := pathCurrency(r)
	if err != nil {
		return nil, err
	}
	if currency == "TWD" {
		return nil, httpapi.Reject(http.StatusBadRequest, "TWD 匯率固定為 1，不可刪除")
	}
	ctx := r.Context()
	if err := h.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		if err := store.LockOwner(ctx, tx, lockDomain, id.OwnerID); err != nil {
			return err
		}
		removed, err := dbq.New(tx).RatesDelete(ctx, dbq.RatesDeleteParams{UserID: id.OwnerID, Currency: currency})
		if err == nil && removed == 0 {
			return notFound()
		}
		return err
	}); err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, map[string]bool{"ok": true})
}
