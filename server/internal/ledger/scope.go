package ledger

import (
	"cmp"
	"context"
	"errors"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// 這些錯誤的文字就是 Node 回傳的 reason。
var (
	ErrNotMember = errors.New("not-a-member")
	ErrReadOnly  = errors.New("read-only")
	ErrNotFound  = errors.New("not-found")
	ErrNotOwner  = errors.New("not-owner")
)

// Scope 是 MCP、API Token 和排程可以存取的帳本範圍。
type Scope struct {
	LedgerID string
	OwnerID  string // 資料擁有者，查詢與寫入都用這個
	Role     auth.Role
	Shared   bool
	Name     string
	Timezone string
}

// ResolveScope 對應 resolveLedgerScope，給沒有 Cookie 與標頭的用戶端使用。
//
// userID 是憑證所屬的使用者。ledgerID 空白代表個人帳本。每次呼叫都重新查成員資格，
// 不要保存結果。沒有權限時回傳 ErrNotMember、ErrReadOnly 或 ErrNotFound。
// ErrReadOnly 會附上帳本，只能用來寫稽核。
func (s *Service) ResolveScope(ctx context.Context, userID, ledgerID string, write bool) (Scope, error) {
	userID, ledgerID = jsin.Trim(userID), jsin.Trim(ledgerID)
	if userID == "" {
		return Scope{}, ErrNotFound
	}
	if ledgerID == "" {
		var err error
		if ledgerID, err = s.EnsurePersonal(ctx, userID); err != nil {
			return Scope{}, err
		}
	}
	row, found, err := s.member(ctx, userID, ledgerID)
	if err != nil {
		return Scope{}, err
	}
	role := auth.Role(row.Role)
	if !found || !isRole(role) {
		return Scope{}, ErrNotMember
	}
	scope := Scope{
		LedgerID: row.ID, OwnerID: cmp.Or(row.DataOwnerID, userID), Role: role, Shared: row.IsShared == 1,
		Name: row.Name, Timezone: cmp.Or(row.Timezone, usertime.Taipei),
	}
	if write && !CanWrite(role) {
		return scope, ErrReadOnly
	}
	return scope, nil
}

// Summary 是使用者可以選擇的一本帳本。
type Summary struct {
	LedgerID string
	Name     string
	Role     auth.Role
	Shared   bool
}

// ListAuthorized 對應 listAuthorizedLedgers：列出目前仍是成員的帳本。
func (s *Service) ListAuthorized(ctx context.Context, userID string) ([]Summary, error) {
	out := []Summary{}
	if userID = jsin.Trim(userID); userID == "" {
		return out, nil
	}
	if _, err := s.EnsurePersonal(ctx, userID); err != nil {
		return nil, err
	}
	rows, err := s.queries().LedgersOfMember(ctx, userID)
	if err != nil {
		return nil, err
	}
	for _, row := range rows {
		if role := auth.Role(row.Role); isRole(role) {
			out = append(out, Summary{LedgerID: row.ID, Name: row.Name, Role: role, Shared: row.IsShared == 1})
		}
	}
	return out, nil
}

// ResolveBundle 對應 resolveBundleLedger：共用帳本只有擁有者可以備份或還原，
// 其他成員得到 ErrNotOwner。
func (s *Service) ResolveBundle(ctx context.Context, userID, ledgerID string) (Scope, error) {
	scope, err := s.ResolveScope(ctx, userID, ledgerID, false)
	if err != nil {
		return Scope{}, err
	}
	if scope.Shared && scope.Role != auth.RoleOwner {
		return Scope{}, ErrNotOwner
	}
	return scope, nil
}

// AuthorizeRecipient 對應 authorizeLedgerRecipient：寄出排程報表或通知前，
// 確認收件人仍是帳本成員。
func (s *Service) AuthorizeRecipient(ctx context.Context, userID, ledgerID string) (Scope, error) {
	return s.ResolveScope(ctx, userID, ledgerID, false)
}
