package push

import (
	"bytes"
	"cmp"
	"context"
	"encoding/json"
	"io"
	"net/http"
	"slices"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

const maxBody = 10 << 20

// Register 登記推播的操作。推播跟著登入的人，不跟著帳本，所以都用 ActorID。
func Register(rt *httpapi.Router, d *core.Deps) {
	h := handlers{d, From(d)}
	rt.API("push", "GET /api/push/public-key", d.Access.User(h.publicKey))
	rt.API("push", "GET /api/push/preferences", d.Access.User(h.preferences))
	rt.API("push", "PUT /api/push/preferences", d.Access.User(h.updatePreferences))
	rt.API("push", "GET /api/push/subscriptions", d.Access.User(h.list))
	rt.API("push", "POST /api/push/subscriptions", d.Access.User(h.subscribe))
	rt.API("push", "DELETE /api/push/subscriptions/{id}", d.Access.User(h.remove))
	rt.API("push", "POST /api/push/unsubscribe", d.Access.User(h.unsubscribe))
	rt.API("push", "POST /api/push/test", d.Access.User(h.test))
	// 手機 App。Node 沒有這些。
	rt.API("push", "GET /api/push/device", d.Access.User(h.device))
	rt.API("push", "PUT /api/push/device", d.Access.User(h.registerDevice))
	rt.API("push", "DELETE /api/push/device", d.Access.User(h.removeDevice))
	rt.API("push", "POST /api/push/device/test", d.Access.User(h.testDevice))
}

type handlers struct {
	d *core.Deps
	s *Service
}

func noStore(body any) (*httpapi.Response, error) {
	resp, err := httpapi.JSON(http.StatusOK, body)
	if err == nil {
		resp.Header.Set("Cache-Control", "no-store")
	}
	return resp, err
}

func (h handlers) publicKey(r *http.Request, _ auth.Identity) (*httpapi.Response, error) {
	keys, ok := h.s.configured(r.Context())
	return noStore(struct {
		Enabled   bool   `json:"enabled"`
		PublicKey string `json:"publicKey"`
	}{ok, keys.public})
}

func (h handlers) preferences(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	current, err := preferences(r.Context(), dbq.New(h.d.Store.Pool), id.ActorID)
	if err != nil {
		return nil, err
	}
	return noStore(struct {
		Preferences Preferences `json:"preferences"`
		Categories  []string    `json:"categories"`
	}{current, categories})
}

func (h handlers) updatePreferences(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body, err := io.ReadAll(io.LimitReader(r.Body, maxBody))
	if err != nil {
		return nil, err
	}
	// Node 依欄位順序逐項寫入，遇到不是布林值的才停下來，前面的已經生效。
	changes := map[string]bool{}
	wrong := ""
	for _, f := range preferenceFields(body) {
		if !slices.Contains(categories, f.name) {
			continue
		}
		var enabled *bool
		if json.Unmarshal(f.value, &enabled) != nil || enabled == nil {
			wrong = f.name
			break
		}
		changes[f.name] = *enabled
	}
	var current Preferences
	if len(changes) > 0 {
		if current, err = h.s.setPreferences(r.Context(), id.ActorID, changes); err != nil {
			return nil, err
		}
	}
	if wrong != "" {
		return nil, httpapi.RejectBody(http.StatusBadRequest, coded{wrong + " 必須為布林值", "ValidationError", wrong})
	}
	if len(changes) == 0 {
		return nil, httpapi.RejectBody(http.StatusBadRequest, coded{Error: "未提供任何有效的通知種類", Code: "ValidationError"})
	}
	return httpapi.JSON(http.StatusOK, struct {
		OK          bool        `json:"ok"`
		Preferences Preferences `json:"preferences"`
	}{true, current})
}

type field struct {
	name  string
	value json.RawMessage
}

// preferenceFields 對應 Object.entries(body.preferences ?? body)。
func preferenceFields(body []byte) []field {
	fields := objectFields(body)
	i := slices.IndexFunc(fields, func(f field) bool { return f.name == "preferences" })
	if i < 0 || string(fields[i].value) == "null" {
		return fields
	}
	return objectFields(fields[i].value)
}

// objectFields 照出現的順序列出 JSON 物件的欄位。重複的欄位留在第一次的位置，值以最後一個為準。
// 不是物件或格式錯誤時沒有任何欄位。
func objectFields(raw []byte) []field {
	raw = bytes.TrimPrefix(raw, []byte("\ufeff"))
	if !json.Valid(raw) {
		return nil
	}
	dec := json.NewDecoder(bytes.NewReader(raw))
	if t, err := dec.Token(); err != nil || t != json.Delim('{') {
		return nil
	}
	var out []field
	for dec.More() {
		name, err := dec.Token()
		var f field
		if err = cmp.Or(err, dec.Decode(&f.value)); err != nil {
			return nil
		}
		f.name, _ = name.(string)
		if i := slices.IndexFunc(out, func(seen field) bool { return seen.name == f.name }); i >= 0 {
			out[i] = f
		} else {
			out = append(out, f)
		}
	}
	return out
}

func (h handlers) list(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	devices, err := h.s.devices(r.Context(), id.ActorID, httpapi.Header(r.Header, "X-Push-Endpoint"))
	if err != nil {
		return nil, err
	}
	return noStore(struct {
		Subscriptions    []device `json:"subscriptions"`
		MaxSubscriptions int      `json:"maxSubscriptions"`
		Count            int      `json:"count"`
	}{devices, maxSubscriptions, len(devices)})
}

func (h handlers) subscribe(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	sub, err := parseSubscription(jsin.Read(r.Body, maxBody))
	if err != nil {
		return nil, err
	}
	hold := func(ctx context.Context, tx pgx.Tx) error { return auth.HoldLogin(ctx, tx, id) }
	saved, created, err := h.s.save(r.Context(), hold, id.ActorID, sub, httpapi.Header(r.Header, "User-Agent"))
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, struct {
		OK      bool   `json:"ok"`
		ID      string `json:"id"`
		Created bool   `json:"created"`
	}{true, saved, created})
}

func removed(n int64, err error) (*httpapi.Response, error) {
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, struct {
		OK      bool  `json:"ok"`
		Removed int64 `json:"removed"`
	}{true, n})
}

func (h handlers) remove(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	target := textx.Trim(r.PathValue("id"))
	return removed(dbq.New(h.d.Store.Pool).PushRemoveID(r.Context(), dbq.PushRemoveIDParams{UserID: id.ActorID, ID: target}))
}

func (h handlers) unsubscribe(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	value := jsin.Read(r.Body, maxBody)["endpoint"]
	endpoint, isText := value.(string) // 數字等其他型別不會符合任何訂閱，和 Node 一樣回 removed 0
	if endpoint = textx.Trim(endpoint); value == nil || (isText && endpoint == "") {
		return nil, httpapi.RejectBody(http.StatusBadRequest, coded{Error: "缺少端點", Code: "ValidationError"})
	}
	return removed(dbq.New(h.d.Store.Pool).PushRemoveEndpoint(r.Context(), dbq.PushRemoveEndpointParams{UserID: id.ActorID, Endpoint: endpoint}))
}

func (h handlers) test(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	out, err := h.s.test(r.Context(), id.ActorID)
	if err != nil {
		return nil, err
	}
	switch out.status {
	case statusNoSubscription:
		return nil, httpapi.RejectBody(http.StatusConflict, coded{Error: "尚未訂閱任何裝置", Code: "NoSubscription"})
	case statusFailed:
		return nil, httpapi.RejectBody(http.StatusBadGateway, coded{Error: cmp.Or(out.reason(), "推播發送失敗"), Code: "PushFailed"})
	}
	return httpapi.JSON(http.StatusOK, struct {
		OK        bool `json:"ok"`
		Delivered int  `json:"delivered"`
		Expired   int  `json:"expired"`
	}{true, out.delivered, out.expired})
}
