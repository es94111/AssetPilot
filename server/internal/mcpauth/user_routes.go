package mcpauth

import (
	"cmp"
	"errors"
	"math"
	"net/http"
	"regexp"
	"slices"
	"strings"
	"time"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/textx"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

const (
	maxNameLength = 100
	maxUserBody   = 10 << 20 // 實際上限由 httpapi.Router 控制
)

// RegisterUser 登記 integrations 群組裡的 MCP 憑證與 OAuth 連線管理。
func RegisterUser(rt *httpapi.Router, d *core.Deps) {
	h := userHandlers{d, From(d)}
	rt.API("integrations", "GET /api/user/mcp-credentials", d.Access.User(h.list))
	rt.API("integrations", "POST /api/user/mcp-credentials", d.Access.User(h.create))
	rt.API("integrations", "PATCH /api/user/mcp-credentials/{id}", d.Access.User(h.update))
	rt.API("integrations", "DELETE /api/user/mcp-credentials/{id}", d.Access.User(h.remove))
	rt.API("integrations", "GET /api/user/mcp-oauth-connections", d.Access.User(h.connections))
	rt.API("integrations", "PATCH /api/user/mcp-oauth-connections/{clientId}", d.Access.User(h.updateConnection))
	rt.API("integrations", "DELETE /api/user/mcp-oauth-connections/{clientId}", d.Access.User(h.removeConnection)) // 2026-12-25 新增，Node 沒有
}

type userHandlers struct {
	d *core.Deps
	s *Service
}

var (
	errNoCredential = httpapi.Reject(http.StatusNotFound, "找不到此憑證")
	errNoConnection = httpapi.Reject(http.StatusNotFound, "找不到此連線")
)

func (h userHandlers) list(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	credentials, err := h.s.listCredentials(r.Context(), id.OwnerID)
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, map[string]any{"credentials": credentials})
}

func (h userHandlers) create(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body := jsin.Read(r.Body, maxUserBody)
	name := jsin.Trim(jsin.String(body["name"]))
	if name == "" || textx.Len(name) > maxNameLength {
		return nil, httpapi.Reject(http.StatusBadRequest, "名稱必須為 1~100 字元")
	}
	var expiresAt int64
	if v := body["expiresAt"]; jsin.Truthy(v) {
		var ok bool
		if expiresAt, ok = parseDate(v); !ok {
			return nil, httpapi.Reject(http.StatusBadRequest, "到期時間格式無效")
		}
		if expiresAt <= h.d.NowMS() {
			return nil, httpapi.Reject(http.StatusBadRequest, "到期時間必須為未來時間")
		}
	}
	credential, token, err := h.s.createCredential(r.Context(), id, name, expiresAt)
	if errors.Is(err, errTooManyCredentials) {
		return nil, httpapi.Reject(http.StatusBadRequest, err.Error())
	}
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusCreated, map[string]any{"credential": credential, "token": token})
}

func (h userHandlers) remove(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	revoked, err := h.s.revokeCredential(r.Context(), id.OwnerID, r.PathValue("id"))
	if err != nil {
		return nil, err
	}
	if !revoked {
		return nil, errNoCredential
	}
	return httpapi.JSON(http.StatusOK, map[string]any{"success": true})
}

// ReadToolNames 列出設定頁可以逐項開關的查詢工具。測試會核對 MCP 的實際清單。
var ReadToolNames = []string{"list_ledgers", "list_transactions", "get_transactions_summary", "list_accounts", "list_categories", "list_budgets", "list_recurring", "list_stock_holdings", "list_stock_transactions", "list_stock_dividends", "list_stock_recurring", "get_stock_realized_pl", "get_credit_card_repayment_preview", "list_credit_card_repayments", "list_tags", "list_goals", "list_repayment_plans"}

func readPermissions(r *http.Request, now int64) (permissions, error) {
	body := jsin.Read(r.Body, maxUserBody)
	create, hasCreate := body["allowCreate"]
	note, hasNote := body["allowUpdateNote"]
	var p permissions
	if raw, ok := body["expiresAt"]; ok {
		ms, valid := usertime.GrantDeadline(raw, now)
		if !valid {
			return p, httpapi.Reject(400, "請設定未來的到期時間")
		}
		p.expiry = &ms
	}
	if raw, ok := body["readTools"]; ok {
		list, valid := raw.([]any)
		if !valid {
			return p, httpapi.Reject(400, "請提供查詢工具清單")
		}
		var names []string
		for _, v := range list {
			name, ok := v.(string)
			if !ok || !slices.Contains(ReadToolNames, name) || slices.Contains(names, name) {
				return p, httpapi.Reject(400, "查詢工具名稱無效或重複")
			}
			names = append(names, name)
		}
		p.tools = new(strings.Join(names, " "))
	}
	if !hasCreate && !hasNote && p.tools == nil && p.expiry == nil {
		return p, httpapi.Reject(http.StatusBadRequest, "必須提供 allowCreate 或 allowUpdateNote 其中之一")
	}
	for _, field := range []struct {
		name  string
		value any
		sent  bool
		to    **int64
	}{{"allowCreate", create, hasCreate, &p.create}, {"allowUpdateNote", note, hasNote, &p.updateNote}} {
		if !field.sent {
			continue
		}
		on, ok := field.value.(bool)
		if !ok {
			return p, httpapi.Reject(http.StatusBadRequest, field.name+" 必須為布林值")
		}
		*field.to = new(int64(0))
		if on {
			**field.to = 1
		}
	}
	return p, nil
}

func (h userHandlers) update(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	p, err := readPermissions(r, h.d.NowMS())
	if err != nil {
		return nil, err
	}
	credential, err := h.s.setCredentialPermissions(r.Context(), id.OwnerID, r.PathValue("id"), p)
	if err != nil {
		return nil, err
	}
	if credential == nil {
		return nil, errNoCredential
	}
	if p.tools != nil || p.expiry != nil {
		h.d.Audit.SensitiveAction(r, id, "mcp_credential_update", "success", map[string]string{"mcp_credential_id": credential.ID})
	}
	return httpapi.JSON(http.StatusOK, map[string]any{"credential": credential})
}

func (h userHandlers) connections(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	connections, err := h.s.listConnections(r.Context(), id.OwnerID)
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, map[string]any{"connections": connections})
}

func (h userHandlers) updateConnection(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	p, err := readPermissions(r, h.d.NowMS())
	if err != nil {
		return nil, err
	}
	connection, err := h.s.setConnectionPermissions(r.Context(), id.OwnerID, r.PathValue("clientId"), p)
	if err != nil {
		return nil, err
	}
	if connection == nil {
		return nil, errNoConnection
	}
	if p.tools != nil || p.expiry != nil {
		h.d.Audit.SensitiveAction(r, id, "mcp_connection_update", "success", map[string]string{"mcp_credential_id": connection.ClientID})
	}
	return httpapi.JSON(http.StatusOK, map[string]any{"connection": connection})
}

func (h userHandlers) removeConnection(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	found, err := h.s.disconnect(r.Context(), id.OwnerID, r.PathValue("clientId"))
	if err != nil {
		return nil, err
	}
	if !found {
		return nil, errNoConnection
	}
	return httpapi.JSON(http.StatusOK, map[string]any{"ok": true})
}

var isoDate = regexp.MustCompile(`^(\d{4})(?:-(\d\d)(?:-(\d\d))?)?(?:T(\d\d:\d\d)(:\d\d)?(?:\.(\d+))?(Z|[+-]\d\d:\d\d)?)?$`)

// maxDate 是 JavaScript 日期的上限（毫秒）。
const maxDate = 8.64e15

// parseDate 對應 new Date(value).getTime()，回傳毫秒。
//
// 網頁送的是 toISOString() 的結果。ISO 8601 的寫法與數字和 Node 相同，沒有時區的時刻
// 視為伺服器當地時間。"Apr 29 2027" 這類要靠猜的寫法，以及 2 月 30 日，這裡視為無效。
func parseDate(v any) (int64, bool) {
	if number, ok := v.(float64); ok {
		return int64(number), math.Abs(number) <= maxDate
	}
	text, _ := v.(string)
	m := isoDate.FindStringSubmatch(textx.Trim(text))
	if m == nil {
		return 0, false
	}
	clock, zone, location := cmp.Or(m[4], "00:00"), m[7], time.UTC
	if m[4] != "" && zone == "" {
		location = time.Local
	}
	layout := "2006-01-02T15:04:05.000"
	if zone != "" {
		layout += "Z07:00"
	}
	fraction := (m[6] + "000")[:3] // JavaScript 只保留到毫秒
	at, err := time.ParseInLocation(layout,
		m[1]+"-"+cmp.Or(m[2], "01")+"-"+cmp.Or(m[3], "01")+"T"+clock+cmp.Or(m[5], ":00")+"."+fraction+zone, location)
	return at.UnixMilli(), err == nil
}
