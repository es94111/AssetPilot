// Package ledger 決定一次請求能存取哪一本帳本，並留下帳本稽核。
// 對應 lib/ledgerContext.ts、lib/ledgerPolicy.ts、lib/ledgerScope.ts，
// 以及 lib/apiHelpers.ts 裡每人每天一次的自動工作。
package ledger

import (
	"cmp"
	"context"
	"errors"
	"log/slog"
	"net/http"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/tasks"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// Options 的 Hooks 指向 Guard 使用的同一份 Hooks，共用帳本的自動工作由 Resolve 觸發。
type Options struct {
	Store *store.Store
	Env   config.Env
	Now   func() time.Time
	Log   *slog.Logger
	Tasks *tasks.Group
	Hooks *access.Hooks
}

// Service 實作 access.Ledgers。
type Service struct {
	store *store.Store
	env   config.Env
	now   func() time.Time
	log   *slog.Logger
	tasks *tasks.Group
	hooks *access.Hooks
}

var _ access.Ledgers = (*Service)(nil)

func New(o Options) *Service {
	if o.Hooks == nil {
		o.Hooks = &access.Hooks{}
	}
	return &Service{store: o.Store, env: o.Env, now: o.Now, log: o.Log, tasks: o.Tasks, hooks: o.Hooks}
}

func (s *Service) queries() *dbq.Queries { return dbq.New(s.store.Pool) }

// PersonalID 對應 personalLedgerId。
func PersonalID(userID string) string { return "personal:" + userID }

// EnsurePersonal 對應 ensurePersonalLedger：沒有個人帳本就建立，回傳帳本 ID。
//
// 使用者可能正在被刪除，所以兩句都先用 FOR KEY SHARE 鎖住使用者那一列。
// 重複建立由唯一索引擋下，同時送出的請求會等先到的寫完再略過。
// 兩張表除了主鍵還有別的唯一索引（資料擁有者、每本帳本一位擁有者），
// 所以 ON CONFLICT 不指定欄位。Node 只列主鍵，同時建立時偶爾會失敗。
func (s *Service) EnsurePersonal(ctx context.Context, userID string) (string, error) {
	id, now := PersonalID(userID), s.now().UnixMilli()
	q := s.queries()
	if err := q.LedgerEnsurePersonal(ctx, dbq.LedgerEnsurePersonalParams{LedgerID: id, NowMs: now, UserID: userID}); err != nil {
		return "", err
	}
	return id, q.LedgerEnsurePersonalOwner(ctx, dbq.LedgerEnsurePersonalOwnerParams{LedgerID: id, NowMs: now, UserID: userID})
}

// member 對應 lookupMemberLedger。不是成員和帳本不存在都回傳 false，不加以區分。
func (s *Service) member(ctx context.Context, userID, ledgerID string) (dbq.LedgerForMemberRow, bool, error) {
	row, err := s.queries().LedgerForMember(ctx, dbq.LedgerForMemberParams{UserID: userID, LedgerID: ledgerID})
	if errors.Is(err, pgx.ErrNoRows) {
		return row, false, nil
	}
	return row, err == nil, err
}

// PersonalJobs 對應 requireAuth 裡的 processPersonalRecurring：選到自己參加的非共用帳本才處理。
func (s *Service) PersonalJobs(r *http.Request, id auth.Identity) (bool, error) {
	ledgerID, ok := requestedLedger(r)
	if !ok {
		return false, nil // 接著由 Resolve 回 400
	}
	if ledgerID == "" {
		var err error
		if ledgerID, err = s.EnsurePersonal(r.Context(), id.ActorID); err != nil {
			return false, err
		}
	}
	row, found, err := s.member(r.Context(), id.ActorID, ledgerID)
	return found && row.IsShared == 0 && isRole(auth.Role(row.Role)), err
}

// Resolve 對應 applyLedgerContext。
func (s *Service) Resolve(r *http.Request, id auth.Identity, automatic bool) (auth.Identity, error) {
	ctx := r.Context()
	ledgerID, ok := requestedLedger(r)
	if !ok {
		return auth.Identity{}, httpapi.Reject(http.StatusBadRequest, "帳本識別碼不一致")
	}
	if ledgerID == "" {
		var err error
		if ledgerID, err = s.EnsurePersonal(ctx, id.ActorID); err != nil {
			return auth.Identity{}, err
		}
	}
	row, found, err := s.member(ctx, id.ActorID, ledgerID)
	if err != nil {
		return auth.Identity{}, err
	}
	role := auth.Role(row.Role)
	switch err := checkAccess(role, r.Method, found); {
	case errors.Is(err, ErrReadOnly):
		// 使用者中途離開也要留下紀錄。
		ctx, cancel := detach(ctx, auditTimeout)
		defer cancel()
		if err := s.auditRequest(ctx, r, ledgerID, id, auth.RoleViewer, "denied_read_only"); err != nil {
			return auth.Identity{}, err
		}
		return auth.Identity{}, httpapi.Reject(http.StatusForbidden, "此帳本為唯讀，無法修改資料")
	case err != nil:
		return auth.Identity{}, httpapi.Reject(http.StatusNotFound, "找不到帳本或沒有存取權")
	}

	shared := row.IsShared == 1
	if automatic && row.DataOwnerID != "" && row.DataOwnerID != id.ActorID && role != auth.RoleViewer {
		timezone := cmp.Or(row.Timezone, usertime.Taipei)
		by := access.LedgerActor{LedgerID: ledgerID, ActorID: id.ActorID, Email: id.Email, Role: role}
		if hook := s.hooks.LedgerRecurring; hook != nil {
			hook(ctx, row.DataOwnerID, timezone, by)
		}
		// 手動執行定期定額的端點自己會處理，並把結果回給使用者。
		manual := strings.ToUpper(r.Method) == http.MethodPost && requestPath(r) == "/api/stock-recurring/process"
		if hook := s.hooks.LedgerStockRecurring; hook != nil && shared && !manual {
			hook(ctx, row.DataOwnerID, timezone, by)
		}
	}

	id.OwnerID = row.DataOwnerID
	if shared { // 對應 ledgerTimezoneForUser
		id.Timezone = cmp.Or(row.Timezone, usertime.Taipei)
	}
	id.Ledger = &auth.LedgerAccess{ID: ledgerID, Role: role, Shared: shared}
	return id, nil
}

// detach 讓已經開始的寫入不會因為使用者離開而中斷，和 Node 相同。
func detach(ctx context.Context, limit time.Duration) (context.Context, context.CancelFunc) {
	return context.WithTimeout(context.WithoutCancel(ctx), limit)
}
