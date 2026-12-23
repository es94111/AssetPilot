package ledger

import (
	"context"
	"errors"
	"net/http"
	"slices"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
)

// 拒絕的順序固定：不是成員 404、角色不符 403、個人帳本 400。
// 不是成員和帳本不存在的回應完全相同，不能讓外人知道帳本存在。
func checkManage(found bool, role auth.Role, shared bool, allowed []auth.Role) error {
	switch {
	case !found || !isRole(role):
		return httpapi.Reject(http.StatusNotFound, "找不到帳本或沒有存取權")
	case !slices.Contains(allowed, role):
		return httpapi.Reject(http.StatusForbidden, "沒有管理此帳本的權限")
	case !shared:
		return httpapi.Reject(http.StatusBadRequest, "個人帳本不支援成員管理")
	}
	return nil
}

// manage 對應 requireLedgerMembership 加上 assertSharedLedger，在讀取請求內容之前檢查。
// 會寫入的操作還要在交易裡用 lock 重新檢查一次，這裡的結果可能已經過期。
func (s *Service) manage(ctx context.Context, id auth.Identity, ledgerID string, allowed ...auth.Role) (dbq.LedgerForMemberRow, error) {
	row, found, err := s.member(ctx, id.ActorID, ledgerID)
	if err != nil {
		return row, err
	}
	return row, checkManage(found, auth.Role(row.Role), row.IsShared == 1, allowed)
}

// lock 對應 mutateLedger：鎖住帳本那一列，再用鎖住之後的資料重新檢查權限。
// 同一本帳本的成員與邀請異動都會在這裡排隊。
func lock(ctx context.Context, tx pgx.Tx, id auth.Identity, ledgerID string, allowed ...auth.Role) (auth.Role, error) {
	q := dbq.New(tx)
	shared, err := q.LedgerLockShared(ctx, ledgerID)
	if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		return "", err
	}
	name, err := q.LedgerMemberRole(ctx, dbq.LedgerMemberRoleParams{LedgerID: ledgerID, UserID: id.ActorID})
	if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		return "", err
	}
	role := auth.Role(name)
	return role, checkManage(err == nil, role, shared == 1, allowed)
}

// target 是被管理的成員，找不到時用 missing 回 404。
func target(ctx context.Context, tx pgx.Tx, ledgerID, userID, missing string) (dbq.LedgerMemberDetailRow, error) {
	row, err := dbq.New(tx).LedgerMemberDetail(ctx, dbq.LedgerMemberDetailParams{LedgerID: ledgerID, UserID: userID})
	if errors.Is(err, pgx.ErrNoRows) {
		return row, httpapi.Reject(http.StatusNotFound, missing)
	}
	return row, err
}

type okReply struct {
	OK bool `json:"ok"`
}

// change 在一個交易裡執行一項成員異動，成功時回傳 {"ok":true}。
func (a api) change(r *http.Request, fn func(tx pgx.Tx) error) (*httpapi.Response, error) {
	if err := a.store.InTx(r.Context(), fn); err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, okReply{true})
}

type memberList struct {
	Ledger  memberLedger `json:"ledger"`
	Members []memberItem `json:"members"`
}

type memberLedger struct {
	ID       string `json:"id"`
	Name     string `json:"name"`
	IsShared bool   `json:"isShared"`
	Role     string `json:"role"`
}

type memberItem struct {
	ID          string `json:"id"`
	Email       string `json:"email"`
	DisplayName string `json:"displayName"`
	Role        string `json:"role"`
	JoinedAt    int64  `json:"joinedAt"`
}

// members 是唯一不限共用帳本的操作，個人帳本會列出自己。
func (a api) members(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	row, found, err := a.member(r.Context(), id.ActorID, r.PathValue("ledgerId"))
	if err != nil {
		return nil, err
	}
	if err := checkManage(found, auth.Role(row.Role), true, []auth.Role{auth.RoleOwner, auth.RoleEditor, auth.RoleViewer}); err != nil {
		return nil, err
	}
	rows, err := a.queries().LedgerMemberList(r.Context(), row.ID)
	if err != nil {
		return nil, err
	}
	out := memberList{
		Ledger:  memberLedger{ID: row.ID, Name: row.Name, IsShared: row.IsShared == 1, Role: row.Role},
		Members: make([]memberItem, len(rows)),
	}
	for i, m := range rows {
		out.Members[i] = memberItem{ID: m.ID, Email: m.Email, DisplayName: m.DisplayName, Role: m.Role, JoinedAt: m.JoinedAt}
	}
	return httpapi.JSON(http.StatusOK, out)
}

// invitedRole 只接受可以指派給別人的角色，擁有者要用轉移的方式產生。
func invitedRole(v any) (auth.Role, bool) {
	name, _ := v.(string)
	role := auth.Role(name)
	return role, role == auth.RoleEditor || role == auth.RoleViewer
}

func (a api) changeRole(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ledgerID := r.PathValue("ledgerId")
	if _, err := a.manage(r.Context(), id, ledgerID, auth.RoleOwner); err != nil {
		return nil, err
	}
	body := jsin.Read(r.Body, maxBody)
	userID := jsin.String(body["userId"])
	role, ok := invitedRole(body["role"])
	switch {
	case userID == "" || !ok:
		return nil, httpapi.Reject(http.StatusBadRequest, "請提供成員與 editor/viewer 角色")
	case userID == id.ActorID:
		return nil, httpapi.Reject(http.StatusConflict, "帳本擁有者需透過移交功能變更角色")
	}
	return a.change(r, func(tx pgx.Tx) error { return a.setRole(r.Context(), tx, id, ledgerID, userID, role) })
}

type roleMetadata struct {
	Role auth.Role `json:"role"`
}

func (s *Service) setRole(ctx context.Context, tx pgx.Tx, id auth.Identity, ledgerID, userID string, role auth.Role) error {
	if _, err := lock(ctx, tx, id, ledgerID, auth.RoleOwner); err != nil {
		return err
	}
	member, err := target(ctx, tx, ledgerID, userID, "找不到成員")
	if err != nil {
		return err
	}
	if auth.Role(member.Role) == auth.RoleOwner {
		return httpapi.Reject(http.StatusConflict, "請使用移交擁有者功能")
	}
	if err := dbq.New(tx).LedgerSetRole(ctx, dbq.LedgerSetRoleParams{Role: string(role), LedgerID: ledgerID, UserID: userID}); err != nil {
		return err
	}
	entry := s.entry(id, ledgerID, auth.RoleOwner, "member.role_changed", "members", userID)
	entry.Metadata = roleMetadata{role}
	return WriteAudit(ctx, tx, s.now().UnixMilli(), entry)
}

func (a api) removeMember(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ledgerID := r.PathValue("ledgerId")
	if _, err := a.manage(r.Context(), id, ledgerID, auth.RoleOwner); err != nil {
		return nil, err
	}
	userID := jsin.String(jsin.Read(r.Body, maxBody)["userId"])
	if userID == "" || userID == id.ActorID {
		return nil, httpapi.Reject(http.StatusBadRequest, "請由其他帳本管理員移除成員，或使用離開功能")
	}
	return a.change(r, func(tx pgx.Tx) error { return a.remove(r.Context(), tx, id, ledgerID, userID) })
}

func (s *Service) remove(ctx context.Context, tx pgx.Tx, id auth.Identity, ledgerID, userID string) error {
	if _, err := lock(ctx, tx, id, ledgerID, auth.RoleOwner); err != nil {
		return err
	}
	member, err := target(ctx, tx, ledgerID, userID, "找不到成員")
	if err != nil {
		return err
	}
	if auth.Role(member.Role) == auth.RoleOwner {
		return httpapi.Reject(http.StatusConflict, "請先移交帳本擁有權，再移除擁有者")
	}
	return s.drop(ctx, tx, userID, member.Email, s.entry(id, ledgerID, auth.RoleOwner, "member.removed", "members", userID))
}

func (a api) leave(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ledgerID := r.PathValue("ledgerId")
	row, err := a.manage(r.Context(), id, ledgerID, auth.RoleOwner, auth.RoleEditor, auth.RoleViewer)
	if err != nil {
		return nil, err
	}
	if auth.Role(row.Role) == auth.RoleOwner {
		return nil, httpapi.Reject(http.StatusConflict, "移交帳本擁有權後才能離開")
	}
	return a.change(r, func(tx pgx.Tx) error { return a.quit(r.Context(), tx, id, ledgerID) })
}

func (s *Service) quit(ctx context.Context, tx pgx.Tx, id auth.Identity, ledgerID string) error {
	role, err := lock(ctx, tx, id, ledgerID, auth.RoleEditor, auth.RoleViewer)
	if err != nil {
		return err
	}
	return s.drop(ctx, tx, id.ActorID, id.Email, s.entry(id, ledgerID, role, "member.left", "members", id.ActorID))
}

// drop 移除成員，並撤銷還沒接受的邀請，舊連結才不能讓對方再加入。
func (s *Service) drop(ctx context.Context, tx pgx.Tx, userID, email string, entry AuditEntry) error {
	q, now := dbq.New(tx), s.now().UnixMilli()
	if err := q.LedgerRemoveMember(ctx, dbq.LedgerRemoveMemberParams{LedgerID: entry.LedgerID, UserID: userID}); err != nil {
		return err
	}
	if err := q.LedgerRevokeInvitationsTo(ctx, dbq.LedgerRevokeInvitationsToParams{
		NowMs: now, LedgerID: entry.LedgerID, Email: auth.NormalizeEmail(email),
	}); err != nil {
		return err
	}
	return WriteAudit(ctx, tx, now, entry)
}

type transferred struct {
	OK         bool   `json:"ok"`
	NewOwnerID string `json:"newOwnerId"`
}

func (a api) transfer(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ledgerID := r.PathValue("ledgerId")
	if _, err := a.manage(r.Context(), id, ledgerID, auth.RoleOwner); err != nil {
		return nil, err
	}
	userID := jsin.String(jsin.Read(r.Body, maxBody)["userId"])
	if userID == "" || userID == id.ActorID {
		return nil, httpapi.Reject(http.StatusBadRequest, "請選擇另一位帳本成員")
	}
	if err := a.store.InTx(r.Context(), func(tx pgx.Tx) error { return a.handOver(r.Context(), tx, id, ledgerID, userID) }); err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, transferred{true, userID})
}

func (s *Service) handOver(ctx context.Context, tx pgx.Tx, id auth.Identity, ledgerID, userID string) error {
	if _, err := lock(ctx, tx, id, ledgerID, auth.RoleOwner); err != nil {
		return err
	}
	const missing = "找不到可接任的成員"
	member, err := target(ctx, tx, ledgerID, userID, missing)
	if err != nil {
		return err
	}
	if member.IsActive != 1 {
		return httpapi.Reject(http.StatusNotFound, missing)
	}
	q, now := dbq.New(tx), s.now().UnixMilli()
	changed, err := q.LedgerSetOwner(ctx, dbq.LedgerSetOwnerParams{NewOwner: userID, NowMs: now, LedgerID: ledgerID, OldOwner: id.ActorID})
	if err != nil {
		return err
	}
	if changed != 1 {
		return httpapi.Reject(http.StatusConflict, "帳本擁有權已變更，請重新整理")
	}
	// 每本帳本只能有一位擁有者（唯一索引），要先降級再升級。
	for _, p := range []dbq.LedgerSetRoleParams{
		{Role: string(auth.RoleEditor), LedgerID: ledgerID, UserID: id.ActorID},
		{Role: string(auth.RoleOwner), LedgerID: ledgerID, UserID: userID},
	} {
		if err := q.LedgerSetRole(ctx, p); err != nil {
			return err
		}
	}
	return WriteAudit(ctx, tx, now, s.entry(id, ledgerID, auth.RoleOwner, "ledger.ownership_transferred", "members", userID))
}
