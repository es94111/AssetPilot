package ledger

import (
	"cmp"
	"context"
	"math"
	"net/http"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/letter"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/textx"
	"github.com/es94111/AssetPilot/server/internal/userdefaults"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

const maxBody = 1 << 20

// SendMail 寄出一封信，回傳 nil 才代表已經寄出。
type SendMail func(ctx context.Context, to string, mail letter.Letter) error

// Links 是要用到寄信、推播與註冊規則的部分。core 會用到這個套件，所以不能直接匯入它們，由 routes 接上。
type Links struct {
	Mail SendMail
	// Invited 告訴收件人有新的邀請，在背景執行。
	Invited func(email string)
	// Joined 推播給擁有者，回傳 false 代表沒有送到，要改用寄信。
	Joined func(ctx context.Context, ownerID, invitationID string) (told bool, err error)
	// CanRegister 是這個信箱照現在的規則能不能建立帳號，不看有沒有帳號。
	CanRegister func(ctx context.Context, email string) (bool, error)
}

type api struct {
	*Service
	links Links
	guard *access.Guard
}

// Register 登記 ledgers 群組。這些 API 管理帳本本身，不受 X-Ledger-Id 影響。
func (s *Service) Register(rt *httpapi.Router, guard *access.Guard, links Links) {
	a := api{s, links, guard}
	rt.API("ledgers", "POST /api/ledgers/invitations/preview", a.preview) // 登入前就要用，自己決定給多少
	for pattern, h := range map[string]access.Handler{
		"GET /api/ledgers":                           a.list,
		"POST /api/ledgers":                          a.create,
		"PATCH /api/ledgers/{ledgerId}":              a.rename,
		"GET /api/ledgers/{ledgerId}/audit":          a.auditLog,
		"GET /api/ledgers/{ledgerId}/members":        a.members,
		"POST /api/ledgers/{ledgerId}/members":       a.invite,
		"PATCH /api/ledgers/{ledgerId}/members":      a.changeRole,
		"DELETE /api/ledgers/{ledgerId}/members":     a.removeMember,
		"POST /api/ledgers/{ledgerId}/leave":         a.leave,
		"POST /api/ledgers/{ledgerId}/transfer":      a.transfer,
		"GET /api/ledgers/{ledgerId}/invitations":    a.invitations,
		"DELETE /api/ledgers/{ledgerId}/invitations": a.revokeInvitation,
		"GET /api/ledgers/invitations":               a.received,
		"POST /api/ledgers/invitations/accept":       a.accept,
		"POST /api/ledgers/invitations/decline":      a.decline,
	} {
		rt.API("ledgers", pattern, guard.User(h))
	}
}

type listItem struct {
	ID          string `json:"id"`
	Name        string `json:"name"`
	IsShared    bool   `json:"isShared"`
	IsPersonal  bool   `json:"isPersonal"`
	Role        string `json:"role"`
	OwnerUserID string `json:"ownerUserId"`
	MemberCount int64  `json:"memberCount"`
	CreatedAt   int64  `json:"createdAt"`
	Timezone    string `json:"timezone"`
}

func (a api) list(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	if _, err := a.EnsurePersonal(r.Context(), id.ActorID); err != nil {
		return nil, err
	}
	rows, err := a.queries().LedgerList(r.Context(), id.ActorID)
	if err != nil {
		return nil, err
	}
	out := make([]listItem, 0, len(rows))
	for _, row := range rows {
		if !isRole(auth.Role(row.Role)) { // 和 ListAuthorized 一樣，舊資料的不明角色不算成員。
			continue
		}
		shared, timezone := row.IsShared == 1, id.Timezone
		if shared { // 對應 ledgerTimezoneForUser
			timezone = cmp.Or(row.Timezone, usertime.Taipei)
		}
		out = append(out, listItem{
			ID: row.ID, Name: row.Name, IsShared: shared, IsPersonal: !shared, Role: row.Role, OwnerUserID: row.OwnerUserID,
			MemberCount: row.MemberCount, CreatedAt: row.CreatedAt, Timezone: timezone,
		})
	}
	return httpapi.JSON(http.StatusOK, out)
}

type created struct {
	ID          string    `json:"id"`
	Name        string    `json:"name"`
	IsShared    bool      `json:"isShared"`
	Role        auth.Role `json:"role"`
	MemberCount int       `json:"memberCount"`
}

// ledgerName 讀出並檢查帳本名稱，建立與改名的規則相同。
func ledgerName(body jsin.Body) (string, error) {
	name := jsin.Trim(jsin.String(body["name"]))
	if name == "" || textx.Len(name) > 80 {
		return "", httpapi.Reject(http.StatusBadRequest, "帳本名稱必須為 1 至 80 個字元")
	}
	return name, nil
}

func (a api) create(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	name, err := ledgerName(jsin.Read(r.Body, maxBody))
	if err != nil {
		return nil, err
	}
	now, ledgerID, dataOwner := a.now().UnixMilli(), ids.New(), store.LedgerOwnerPrefix+ids.New()
	entry := a.entry(id, ledgerID, auth.RoleOwner, "ledger.created", "ledgers", ledgerID)
	entry.IPAddress, entry.UserAgent = forwardedFor(r), httpapi.Header(r.Header, "User-Agent")
	err = a.store.InTx(r.Context(), func(tx pgx.Tx) error {
		q := dbq.New(tx)
		if err := q.LedgerCreate(r.Context(), dbq.LedgerCreateParams{
			ID: ledgerID, Name: name, OwnerID: id.ActorID, DataOwnerID: dataOwner, Timezone: id.Timezone, NowMs: now,
		}); err != nil {
			return err
		}
		if err := q.LedgerAddMember(r.Context(), dbq.LedgerAddMemberParams{
			LedgerID: ledgerID, UserID: id.ActorID, Role: string(auth.RoleOwner), JoinedAt: now,
		}); err != nil {
			return err
		}
		if err := userdefaults.CreateLedger(r.Context(), tx, dataOwner, a.now()); err != nil {
			return err
		}
		return WriteAudit(r.Context(), tx, now, entry)
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusCreated, created{ID: ledgerID, Name: name, IsShared: true, Role: auth.RoleOwner, MemberCount: 1})
}

// entry 是一筆由登入者操作、結果為成功的帳本稽核。
func (s *Service) entry(id auth.Identity, ledgerID string, role auth.Role, action, resource, resourceID string) AuditEntry {
	return AuditEntry{
		LedgerID: ledgerID, ActorID: id.ActorID, ActorEmail: id.Email, ActorRole: role,
		Action: action, ResourceType: resource, ResourceID: resourceID, Result: "success",
	}
}

type auditItem struct {
	ID           string `json:"id"`
	ActorUserID  string `json:"actorUserId"`
	ActorEmail   string `json:"actorEmail"`
	ActorRole    string `json:"actorRole"`
	Action       string `json:"action"`
	ResourceType string `json:"resourceType"`
	ResourceID   string `json:"resourceId"`
	Result       string `json:"result"`
	IPAddress    string `json:"ipAddress"`
	UserAgent    string `json:"userAgent"`
	Metadata     string `json:"metadata"` // JSON 文字，不是物件
	CreatedAt    int64  `json:"createdAt"`
}

func (a api) auditLog(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ledgerID := r.PathValue("ledgerId")
	if _, err := a.manage(r.Context(), id, ledgerID, auth.RoleOwner); err != nil {
		return nil, err
	}
	limit := jsin.Number(queryParam(r.URL.RawQuery, "limit"))
	if limit == 0 || math.IsNaN(limit) {
		limit = 100
	}
	rows, err := a.queries().LedgerAuditLog(r.Context(), dbq.LedgerAuditLogParams{
		LedgerID: ledgerID, MaxRows: int32(max(1, min(200, math.Trunc(limit)))),
	})
	if err != nil {
		return nil, err
	}
	out := make([]auditItem, len(rows))
	for i, row := range rows {
		out[i] = auditItem{
			ID: row.ID, ActorUserID: row.ActorUserID, ActorEmail: row.ActorEmail, ActorRole: row.ActorRole,
			Action: row.Action, ResourceType: row.ResourceType, ResourceID: row.ResourceID, Result: row.Result,
			IPAddress: row.IpAddress, UserAgent: row.UserAgent, Metadata: cmp.Or(row.Metadata, "{}"), CreatedAt: row.CreatedAt,
		}
	}
	return httpapi.JSON(http.StatusOK, out)
}
