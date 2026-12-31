package usersettings

import (
	"encoding/json"
	"errors"
	"math"
	"net/http"
	"net/url"
	"regexp"
	"slices"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

const maxBody = 10 << 20

type handlers struct{ d *core.Deps }

// Register 登記個人資料與偏好設定，屬於 profile 群組。
func Register(rt *httpapi.Router, d *core.Deps) {
	h := handlers{d}
	rt.API("profile", "GET /api/users/me", d.Access.User(h.me))
	rt.API("profile", "PATCH /api/users/me/timezone", d.Access.User(h.timezone))
	rt.API("profile", "GET /api/user/settings/dashboard", d.Access.User(h.dashboard))
	rt.API("profile", "PUT /api/user/settings/dashboard", d.Access.User(h.saveDashboard))
	rt.API("profile", "PUT /api/user/settings/home", d.Access.User(h.saveHome))
	rt.API("profile", "PUT /api/user/settings/start", d.Access.User(h.saveStart))
	rt.API("profile", "GET /api/user/settings/default-currency", d.Access.User(h.defaultCurrency))
	rt.API("profile", "PUT /api/user/settings/default-currency", d.Access.User(h.saveDefaultCurrency))
	rt.API("profile", "GET /api/user/settings/pinned-currencies", d.Access.User(h.pinned))
	rt.API("profile", "PUT /api/user/settings/pinned-currencies", d.Access.User(h.savePinned))
}

// first 對應 body.a ?? body.b。ok 為 false 代表結果是 undefined。
func first(body jsin.Body, a, b string) (value any, ok bool) {
	if v := body[a]; v != nil {
		return v, true
	}
	value, ok = body[b]
	return value, ok
}

type fieldError struct {
	Error   string `json:"error"`
	Field   string `json:"field"`
	Message string `json:"message"`
}

func invalid(field, message string) error {
	return httpapi.RejectBody(http.StatusBadRequest, fieldError{"ValidationError", field, message})
}

type conflictError struct {
	Error           string  `json:"error"`
	ServerUpdatedAt float64 `json:"serverUpdatedAt"`
	Message         string  `json:"message"`
}

func private(resp *httpapi.Response, err error) (*httpapi.Response, error) {
	if err == nil {
		resp.Header.Set("Cache-Control", "private, no-store")
	}
	return resp, err
}

func (h handlers) dashboard(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	d, err := LoadDashboard(r, h.d.Store.Pool, id.ActorID)
	if err != nil {
		return nil, err
	}
	return private(httpapi.JSON(http.StatusOK, d))
}

// saveDashboard 只把版面寫進這個瀏覽器的 Cookie，不寫資料庫。
func (h handlers) saveDashboard(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body := jsin.Read(r.Body, maxBody)
	switch body["layout"].(type) {
	case map[string]any, []any:
	default:
		return nil, invalid("layout", "Dashboard layout is required")
	}
	raw, ok := first(body, "expectedUpdatedAt", "expected_updated_at")
	expected := jsin.Number(raw)
	if !ok || math.IsInf(expected, 0) || !(expected >= 0) {
		return private(httpapi.JSON(http.StatusBadRequest,
			fieldError{"ValidationError", "expectedUpdatedAt", "Dashboard version is required"}))
	}
	current, err := LoadDashboard(r, h.d.Store.Pool, id.ActorID)
	if err != nil {
		return nil, err
	}
	if expected != current.UpdatedAt {
		return private(httpapi.JSON(http.StatusConflict, conflictError{
			"OptimisticLockConflict", current.UpdatedAt, "This dashboard changed after you opened it. Refresh and try again.",
		}))
	}
	now := h.d.Now()
	saved := Dashboard{Layout: normalizeDashboardLayout(body["layout"]), UpdatedAt: max(float64(now.UnixMilli()), expected+1)}
	resp, err := private(httpapi.JSON(http.StatusOK, saved))
	if err != nil {
		return nil, err
	}
	const year = 365 * 24 * time.Hour
	resp.Cookies = []*http.Cookie{{
		Name: DashboardCookieName(id.ActorID),
		// serializeDashboardLayoutCookie 編碼一次，Next.js 寫 Cookie 時再編碼一次，舊的 Cookie 才讀得回來。
		Value: url.QueryEscape(url.QueryEscape(string(resp.Body))),
		Path:  "/", MaxAge: int(year / time.Second), Expires: now.Add(year),
		HttpOnly: true, Secure: h.d.Env.Production(), SameSite: http.SameSiteLaxMode,
	}}
	return resp, nil
}

type currencyBody struct {
	DefaultCurrency string `json:"defaultCurrency"`
	UpdatedAt       int64  `json:"updatedAt"`
}

func (h handlers) defaultCurrency(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	c, err := LoadCurrency(r.Context(), h.d.Store.Pool, id.OwnerID, h.d.NowMS())
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, currencyBody{c.Default, c.UpdatedAt})
}

// save 在交易裡鎖住設定再寫入：沒有設定時用 create 新增，否則檢查版本後用 update 修改。
func (h handlers) save(r *http.Request, userID string, body jsin.Body, create dbq.UsersettingsCreateCurrencyParams,
	update func(*dbq.Queries, dbq.UsersettingsLockCurrencyRow) error,
) error {
	ctx := r.Context()
	return h.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		q := dbq.New(tx)
		created, err := q.UsersettingsCreateCurrency(ctx, create)
		if err != nil || created > 0 {
			return err
		}
		row, err := q.UsersettingsLockCurrency(ctx, userID)
		if err != nil {
			return err
		}
		var version int64
		if row.UpdatedAt != nil {
			version = *row.UpdatedAt
		}
		if expected, _ := first(body, "expected_updated_at", "expectedUpdatedAt"); expected != nil && jsin.Number(expected) != float64(version) {
			return httpapi.RejectBody(http.StatusConflict, conflictError{
				"OptimisticLockConflict", float64(version), "此筆已被其他裝置修改，請重新整理後再操作",
			})
		}
		next := create.UpdatedAt // 指向呼叫端的變數，寫入與回應都用更新後的值
		*next = httpapi.NextVersion(*next, version)
		return update(q, row)
	})
}

var letters = regexp.MustCompile(`^[A-Za-z]{3}$`)

func (h handlers) saveDefaultCurrency(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body := jsin.Read(r.Body, maxBody)
	raw, _ := first(body, "defaultCurrency", "currency")
	code := textx.Trim(jsin.String(raw))
	if !letters.MatchString(code) || NormalizeDefaultCurrency(code) != textx.Upper(code) {
		return nil, invalid("defaultCurrency", "請輸入有效的 ISO 4217 幣別代碼")
	}
	code = textx.Upper(code)
	now := h.d.NowMS()
	list, err := json.Marshal([]string{code})
	if err != nil {
		return nil, err
	}
	err = h.save(r, id.OwnerID, body,
		dbq.UsersettingsCreateCurrencyParams{UserID: id.OwnerID, PinnedCurrencies: new(string(list)), DefaultCurrency: &code, UpdatedAt: &now},
		func(q *dbq.Queries, _ dbq.UsersettingsLockCurrencyRow) error {
			return q.UsersettingsSetDefaultCurrency(r.Context(), dbq.UsersettingsSetDefaultCurrencyParams{DefaultCurrency: &code, UpdatedAt: &now, UserID: id.OwnerID})
		})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, currencyBody{code, now})
}

type pinnedBody struct {
	Pinned          any    `json:"pinnedCurrencies"`
	DefaultCurrency string `json:"defaultCurrency"`
	UpdatedAt       int64  `json:"updatedAt"`
}

func (h handlers) pinned(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	q, now := dbq.New(h.d.Store.Pool), h.d.NowMS()
	// 這裡照原值輸出預設幣別，不像 LoadCurrency 會修正無效的代碼。
	row, err := q.UsersettingsCurrency(r.Context(), id.OwnerID)
	if errors.Is(err, pgx.ErrNoRows) {
		if err := q.UsersettingsInsertCurrency(r.Context(), dbq.UsersettingsInsertCurrencyParams{UserID: id.OwnerID, UpdatedAt: &now}); err != nil {
			return nil, err
		}
		row, err = q.UsersettingsCurrency(r.Context(), id.OwnerID)
	}
	if err != nil {
		return nil, err
	}
	out := pinnedBody{Pinned: []string{fallbackCurrency}, DefaultCurrency: fallbackCurrency}
	if row.PinnedCurrencies != nil {
		if list, ok := parseJSON(*row.PinnedCurrencies).([]any); ok {
			out.Pinned = list
		}
	}
	if row.DefaultCurrency != nil && *row.DefaultCurrency != "" {
		out.DefaultCurrency = *row.DefaultCurrency
	}
	if row.UpdatedAt != nil {
		out.UpdatedAt = *row.UpdatedAt
	}
	return httpapi.JSON(http.StatusOK, out)
}

var currencyPattern = regexp.MustCompile(`^[A-Z]{3}$`)

func (h handlers) savePinned(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body := jsin.Read(r.Body, maxBody)
	list, _ := body["pinnedCurrencies"].([]any)
	if len(list) < 1 || len(list) > 50 {
		return nil, invalid("pinnedCurrencies", "常用幣別數量需介於 1~50")
	}
	codes := []string{}
	for _, item := range list {
		code := ""
		if jsin.Truthy(item) {
			code = textx.Upper(jsin.Text(item))
		}
		if !currencyPattern.MatchString(code) {
			return nil, invalid("pinnedCurrencies", "幣別格式不正確："+jsin.Text(item))
		}
		if !slices.Contains(codes, code) {
			codes = append(codes, code)
		}
	}
	if !slices.Contains(codes, fallbackCurrency) {
		codes = slices.Insert(codes, 0, fallbackCurrency)
	}
	text, err := json.Marshal(codes)
	if err != nil {
		return nil, err
	}
	now := h.d.NowMS()
	out := pinnedBody{Pinned: codes, DefaultCurrency: fallbackCurrency}
	err = h.save(r, id.OwnerID, body,
		dbq.UsersettingsCreateCurrencyParams{UserID: id.OwnerID, PinnedCurrencies: new(string(text)), DefaultCurrency: new(fallbackCurrency), UpdatedAt: &now},
		func(q *dbq.Queries, row dbq.UsersettingsLockCurrencyRow) error {
			current := ""
			if row.DefaultCurrency != nil {
				current = *row.DefaultCurrency
			}
			out.DefaultCurrency = NormalizeDefaultCurrency(current) // 無效的代碼順便修正，和 LoadCurrency 相同
			return q.UsersettingsSetPinned(r.Context(), dbq.UsersettingsSetPinnedParams{
				PinnedCurrencies: new(string(text)), DefaultCurrency: &out.DefaultCurrency, UpdatedAt: &now, UserID: id.OwnerID,
			})
		})
	if err != nil {
		return nil, err
	}
	out.UpdatedAt = now
	return httpapi.JSON(http.StatusOK, out)
}
