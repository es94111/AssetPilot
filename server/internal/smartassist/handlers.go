package smartassist

import (
	"net/http"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

const (
	maxBody      = 10 << 20 // 入口的上限
	maxSignature = 400
	maxNote      = 200
)

type handlers struct{ d *core.Deps }

// RegisterRecurring 登記固定收支建議與忽略，群組名稱 recurring。
func RegisterRecurring(rt *httpapi.Router, d *core.Deps) {
	h := handlers{d}
	rt.API("recurring", "GET /api/recurring/suggestions", d.Access.User(h.recurring, access.SkipAutomatic()))
	rt.API("recurring", "POST /api/recurring/suggestions/dismiss", d.Access.LedgerWrite(h.dismiss, access.SkipAutomatic()))

	apitoken.BindLedger(rt, d, "GET /api/recurring/suggestions", h.recurring, apitoken.ActivityRead, apitoken.TransactionsRead)
	apitoken.BindLedger(rt, d, "POST /api/recurring/suggestions/dismiss", h.dismiss, apitoken.RecurringWrite)
}

// RegisterTransactions 登記交易分類建議，群組名稱 transactions。
func RegisterTransactions(rt *httpapi.Router, d *core.Deps) {
	h := handlers{d}
	rt.API("transactions", "GET /api/transactions/suggestions", d.Access.User(h.categories, access.SkipAutomatic()))

	apitoken.BindLedger(rt, d, "GET /api/transactions/suggestions", h.categories, apitoken.ActivityRead, apitoken.TransactionsRead, apitoken.CategoriesRead)
}

// RegisterProfile 登記智慧輔助開關，群組名稱 profile。
func RegisterProfile(rt *httpapi.Router, d *core.Deps) {
	h := handlers{d}
	rt.API("profile", "GET /api/user/settings/smart-assist", d.Access.User(h.enabled, access.SkipAutomatic()))
	rt.API("profile", "PUT /api/user/settings/smart-assist", d.Access.User(h.setEnabled, access.SkipAutomatic()))
}

type suggestionList[T any] struct {
	Enabled     bool `json:"enabled"`
	Suggestions []T  `json:"suggestions"`
}

// suggest 檢查操作者的開關，開啟時才計算建議。
func suggest[T any](r *http.Request, d *core.Deps, id auth.Identity, load func() ([]T, error)) (*httpapi.Response, error) {
	on, err := Enabled(r.Context(), d.Store.Pool, id.ActorID)
	if err != nil {
		return nil, err
	}
	list := suggestionList[T]{Enabled: on}
	if on {
		if list.Suggestions, err = load(); err != nil {
			return nil, err
		}
	}
	return httpapi.JSON(http.StatusOK, list)
}

func (h handlers) recurring(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	return suggest(r, h.d, id, func() ([]RecurringSuggestion, error) {
		return RecurringSuggestions(r.Context(), h.d.Store.Pool, id.OwnerID, id.Timezone, h.d.Now())
	})
}

func (h handlers) categories(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	query := r.URL.Query()
	typ := "expense"
	if query.Get("type") == "income" {
		typ = "income"
	}
	note := textx.Slice(query.Get("note"), maxNote)
	return suggest(r, h.d, id, func() ([]categorySuggestion, error) {
		return categorySuggestions(r.Context(), h.d.Store.Pool, id.OwnerID, id.Timezone, h.d.Now(), typ, note)
	})
}

type invalidField struct {
	Error   string `json:"error"`
	Field   string `json:"field"`
	Message string `json:"message"`
}

// dismiss 只寫入一句 upsert，同一個簽章重送時更新時間，不需要另外上鎖。
func (h handlers) dismiss(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	signature := jsin.Trim(jsin.String(jsin.Read(r.Body, maxBody)["signature"]))
	if signature == "" || textx.Len(signature) > maxSignature {
		return nil, httpapi.RejectBody(http.StatusBadRequest, invalidField{"ValidationError", "signature", "signature 格式無效"})
	}
	err := h.d.Store.InTx(r.Context(), func(tx pgx.Tx) error {
		if err := store.HoldOwner(r.Context(), tx, id.OwnerID); err != nil {
			return err
		}
		return dbq.New(tx).SmartassistDismiss(r.Context(), dbq.SmartassistDismissParams{
			UserID: id.OwnerID, Signature: signature, DismissedAt: h.d.NowMS(),
		})
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, struct {
		Dismissed bool `json:"dismissed"`
	}{true})
}

type setting struct {
	Enabled bool `json:"enabled"`
}

func (h handlers) enabled(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	on, err := Enabled(r.Context(), h.d.Store.Pool, id.ActorID)
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, setting{on})
}

// setEnabled 對應 setSmartAssistEnabled。一句 upsert 就完成，只改開關與時間，保留其他設定。
func (h handlers) setEnabled(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	on, ok := jsin.Read(r.Body, maxBody)["enabled"].(bool)
	if !ok {
		return nil, httpapi.RejectBody(http.StatusBadRequest, invalidField{"ValidationError", "enabled", "enabled 必須為布林值"})
	}
	now, value := h.d.NowMS(), int64(0)
	if on {
		value = 1
	}
	err := dbq.New(h.d.Store.Pool).SmartassistSetEnabled(r.Context(), dbq.SmartassistSetEnabledParams{
		UserID: id.ActorID, UpdatedAt: &now, Enabled: value,
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, setting{on})
}
