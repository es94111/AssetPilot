package webhooks

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"math"
	"net/http"
	"strings"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
)

type createdBody struct {
	Subscription subscription `json:"subscription"`
	Secret       string       `json:"secret"`
}

type auditMetadata struct {
	ID     string `json:"webhook_subscription_id"`
	URL    string `json:"webhook_url,omitzero"`
	Events string `json:"webhook_events,omitzero"`
}

func metadata(s subscription) auditMetadata {
	return auditMetadata{ID: s.ID, URL: s.URL, Events: strings.Join(s.Events, " ")}
}

// api 是 /api/user/webhooks 與 /api/v1/webhooks 共用的處理函式，兩邊只差讀本文、錯誤與回應的格式。
type api struct {
	s        *Service
	body     func(*http.Request) (jsin.Body, error)
	respond  func(status int, body any) (*httpapi.Response, error)
	reject   func(*apitoken.Error) error
	notFound error
	deleted  string // 刪除成功時設為 true 的欄位
	limit    func(*http.Request) (float64, error)
}

// caller 是送出請求的人。hold 確認他的登入或 API Token 到寫入時仍有效。
type caller struct {
	auth.Identity
	hold hold
}

type handler func(*http.Request, caller) (*httpapi.Response, error)

// Register 登記站內的 Webhook 管理，並掛上已登入請求與 API Token 請求順便執行的投遞。
func Register(rt *httpapi.Router, d *core.Deps) {
	s := From(d)
	a := api{
		s: s, body: readBody, respond: httpapi.JSON, reject: (*apitoken.Error).Reject,
		notFound: httpapi.Reject(http.StatusNotFound, "找不到此 Webhook 訂閱"), deleted: "success", limit: userLimit,
	}
	user := func(h handler) httpapi.Handler {
		return d.Access.User(func(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
			return h(r, caller{id, func(ctx context.Context, tx pgx.Tx) error { return auth.HoldLogin(ctx, tx, id) }})
		})
	}
	rt.API("integrations", "GET /api/user/webhooks", user(a.list))
	rt.API("integrations", "POST /api/user/webhooks", user(a.create))
	rt.API("integrations", "PATCH /api/user/webhooks/{id}", user(a.update))
	rt.API("integrations", "DELETE /api/user/webhooks/{id}", user(a.remove))
	rt.API("integrations", "GET /api/user/webhooks/deliveries", user(a.deliveries))

	apitoken.From(d).OnRequest(func(ctx context.Context) error {
		if !s.enabled() {
			return nil
		}
		return s.deliverOnce(ctx)
	})
	if d.Access != nil {
		next := d.Access.Hooks.Maintenance // 其他套件也會掛工作，不能蓋掉
		d.Access.Hooks.Maintenance = func(ctx context.Context, actorID, timezone string) {
			if next != nil {
				next(ctx, actorID, timezone)
			}
			s.maintain(ctx, actorID, timezone)
		}
	}
}

// RegisterV1 登記公開 API。訂閱屬於權杖所屬的使用者本人，不看帳本。
func RegisterV1(rt *httpapi.Router, d *core.Deps) {
	a := api{
		s: From(d), body: apitoken.ReadBody, respond: apitoken.JSON,
		reject:   func(e *apitoken.Error) error { return apitoken.Reject(e.Status, e.Code, e.Message) },
		notFound: apitoken.Reject(http.StatusNotFound, "NotFound", "找不到此 Webhook 訂閱"), deleted: "ok", limit: v1Limit,
	}
	guard := func(h handler) httpapi.Handler {
		return apitoken.From(d).Guard(func(r *http.Request, t apitoken.Token) (*httpapi.Response, error) {
			return h(r, caller{t.Identity(), t.Hold})
		}, apitoken.WebhooksManage)
	}
	rt.API("v1", "GET /api/v1/webhooks", guard(a.list))
	rt.API("v1", "POST /api/v1/webhooks", guard(a.create))
	rt.API("v1", "PATCH /api/v1/webhooks/{id}", guard(a.update))
	rt.API("v1", "DELETE /api/v1/webhooks/{id}", guard(a.remove))
	rt.API("v1", "GET /api/v1/webhooks/deliveries", guard(a.deliveries))
}

func (a api) list(r *http.Request, id caller) (*httpapi.Response, error) {
	list, err := a.s.list(r.Context(), id.OwnerID)
	if err != nil {
		return nil, err
	}
	return a.respond(http.StatusOK, map[string]any{"subscriptions": list})
}

func (a api) create(r *http.Request, id caller) (*httpapi.Response, error) {
	body, err := a.body(r)
	if err != nil && !errors.Is(err, errPrimitive) { // Node 讀不到欄位，等於沒有送
		return nil, err
	}
	created, secret, err := a.s.create(r.Context(), id.hold, id.OwnerID, body["url"], body["events"])
	if err != nil {
		return nil, a.failure(err)
	}
	a.s.d.Audit.SensitiveAction(r, id.Identity, "webhook_subscription_create", "", metadata(created))
	return a.respond(http.StatusCreated, createdBody{created, secret})
}

func (a api) update(r *http.Request, id caller) (*httpapi.Response, error) {
	body, err := a.body(r)
	if err != nil {
		return nil, err
	}
	updated, ok, err := a.s.update(r.Context(), id.hold, id.OwnerID, r.PathValue("id"), body)
	if err != nil {
		return nil, a.failure(err)
	}
	if !ok {
		return nil, a.notFound
	}
	a.s.d.Audit.SensitiveAction(r, id.Identity, "webhook_subscription_update", "", metadata(updated))
	return a.respond(http.StatusOK, map[string]any{"subscription": updated})
}

func (a api) remove(r *http.Request, id caller) (*httpapi.Response, error) {
	target := r.PathValue("id")
	found, err := a.s.remove(r.Context(), id.OwnerID, target)
	if err != nil {
		return nil, err
	}
	if !found {
		return nil, a.notFound
	}
	a.s.d.Audit.SensitiveAction(r, id.Identity, "webhook_subscription_delete", "", auditMetadata{ID: target})
	return a.respond(http.StatusOK, map[string]bool{a.deleted: true})
}

func (a api) deliveries(r *http.Request, id caller) (*httpapi.Response, error) {
	limit, err := a.limit(r)
	if err != nil {
		return nil, err
	}
	list, err := a.s.deliveries(r.Context(), id.OwnerID, query(r, "subscriptionId"), limit)
	if err != nil {
		return nil, err
	}
	return a.respond(http.StatusOK, map[string]any{"deliveries": list})
}

func (a api) failure(err error) error {
	var invalid *apitoken.Error
	if errors.As(err, &invalid) {
		return a.reject(invalid)
	}
	return err
}

const (
	defaultLimit = 50
	maxLimit     = 200
)

func query(r *http.Request, name string) string {
	if values := apitoken.QueryValues(r, name); len(values) > 0 {
		return values[0]
	}
	return ""
}

// userLimit 對應 Number(limit) || 50，再限制在 1 到 200。範圍內的小數在 Node 會讓資料庫出錯而回 500，這裡相同。
func userLimit(r *http.Request) (float64, error) {
	n := jsin.Number(query(r, "limit"))
	if n == 0 || math.IsNaN(n) {
		return defaultLimit, nil
	}
	if n = min(max(n, 1), maxLimit); n != math.Trunc(n) {
		return 0, fmt.Errorf("limit 不是整數: %v", n)
	}
	return n, nil
}

// v1Limit 有送就必須是正整數。
func v1Limit(r *http.Request) (float64, error) {
	values := apitoken.QueryValues(r, "limit")
	if len(values) == 0 {
		return defaultLimit, nil
	}
	n := jsin.Number(values[0])
	if !(n >= 1) || math.IsInf(n, 0) || n != math.Trunc(n) {
		return 0, apitoken.RejectBody(http.StatusBadRequest, map[string]string{
			"error": "limit 必須為正整數", "code": "ValidationError", "field": "limit",
		})
	}
	return n, nil
}

var errPrimitive = errors.New("請求內容是文字、數字或 true，不是物件")

// readBody 對應 request.json().catch(() => ({}))，陣列、null、false、0 和空字串都等於空物件。
//
// 其他文字、數字和 true 回傳 errPrimitive。Node 的 PATCH 遇到時會因為 'url' in body 出錯而回 500，
// 這裡照樣回傳錯誤。
func readBody(r *http.Request) (jsin.Body, error) {
	raw, err := io.ReadAll(r.Body)
	if err != nil {
		return jsin.Body{}, nil
	}
	var v any
	// 用第 1 版 encoding/json 的原因見 jsin.Read。
	if json.Unmarshal(bytes.TrimPrefix(raw, []byte("\ufeff")), &v) != nil {
		return jsin.Body{}, nil
	}
	switch x := v.(type) {
	case map[string]any:
		return x, nil
	case []any:
		return jsin.Body{}, nil
	}
	if jsin.Truthy(v) {
		return jsin.Body{}, errPrimitive
	}
	return jsin.Body{}, nil
}
