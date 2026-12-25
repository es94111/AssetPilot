package ledger

import (
	"context"
	"errors"
	"net/http"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
)

// owned 檢查 id 是不是這本共用帳本的擁有者，給改名與刪除使用。
func (s *Service) owned(ctx context.Context, id auth.Identity, ledgerID string) (dbq.LedgerForMemberRow, error) {
	row, found, err := s.member(ctx, id.ActorID, ledgerID)
	if err != nil {
		return row, err
	}
	if err := checkManage(found, auth.Role(row.Role), true, []auth.Role{auth.RoleOwner}); err != nil {
		return row, err
	}
	if row.IsShared != 1 {
		return row, httpapi.Reject(http.StatusBadRequest, "個人帳本不能改名或刪除")
	}
	return row, nil
}

type renamed struct {
	ID   string `json:"id"`
	Name string `json:"name"`
}

type renameMetadata struct {
	Name     string `json:"name"`
	Previous string `json:"previousName"`
}

func (a api) rename(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ledgerID := r.PathValue("ledgerId")
	if _, err := a.owned(r.Context(), id, ledgerID); err != nil {
		return nil, err
	}
	name, err := ledgerName(jsin.Read(r.Body, maxBody))
	if err != nil {
		return nil, err
	}
	err = a.store.InTx(r.Context(), func(tx pgx.Tx) error {
		if _, err := lock(r.Context(), tx, id, ledgerID, auth.RoleOwner); err != nil {
			return err
		}
		q, now := dbq.New(tx), a.now().UnixMilli()
		previous, err := q.LedgerName(r.Context(), ledgerID)
		if err != nil || previous == name {
			return err
		}
		if err := q.LedgerRename(r.Context(), dbq.LedgerRenameParams{Name: name, NowMs: now, ID: ledgerID}); err != nil {
			return err
		}
		entry := a.entry(id, ledgerID, auth.RoleOwner, "ledger.renamed", "ledgers", ledgerID)
		entry.Metadata = renameMetadata{name, previous}
		return WriteAudit(r.Context(), tx, now, entry)
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, renamed{ledgerID, name})
}

// Deletable 是可以刪除的共用帳本。刪除資料的部分在 userdata，因為它要用到這個套件不能匯入的附件與登入。
type Deletable struct{ ID, Name, DataOwnerID string }

// Deletable 在確認身分以前先檢查一次，明知道不能刪的就不必請對方確認身分。結果可能會過期，刪除時由 Hold 與 Seal 再檢查。
func (s *Service) Deletable(ctx context.Context, id auth.Identity, ledgerID string) (Deletable, error) {
	row, err := s.owned(ctx, id, ledgerID)
	if err != nil {
		return Deletable{}, err
	}
	return Deletable{row.ID, row.Name, row.DataOwnerID}, alone(ctx, s.queries(), ledgerID)
}

// alone 拒絕刪除還有其他成員的帳本，才不會有人的帳突然消失。
func alone(ctx context.Context, q *dbq.Queries, ledgerID string) error {
	members, err := q.LedgerMemberCount(ctx, ledgerID)
	if err != nil || members <= 1 {
		return err
	}
	return httpapi.RejectBody(http.StatusConflict, struct {
		Error string `json:"error"`
		Code  string `json:"code"`
	}{"這本帳本還有其他成員，請先移除成員，或把帳本移交給別人", "ledger_has_members"})
}

// Hold 是刪除的第一步：讓成員、邀請、改名與固定收支的自動記帳排隊，再檢查一次能不能刪。要在各領域的鎖之前呼叫。
//
// 固定收支也是先鎖帳本再鎖各領域，順序相同才不會互相等待。這時一般的寫入還可以繼續，由 Seal 等它們做完。
func (d *Deletable) Hold(ctx context.Context, tx pgx.Tx, id auth.Identity) error {
	if _, err := lock(ctx, tx, id, d.ID, auth.RoleOwner); err != nil {
		return err
	}
	q := dbq.New(tx)
	var err error
	if d.Name, err = q.LedgerName(ctx, d.ID); err != nil {
		return err
	}
	return alone(ctx, q, d.ID)
}

// Seal 在取得各領域的鎖之後呼叫：等進行中的寫入做完，之後的寫入都會在 store.HoldOwner 停下來，
// 刪除提交後得到 store.ErrLedgerGone。
func (d Deletable) Seal(ctx context.Context, tx pgx.Tx) error {
	_, err := dbq.New(tx).LedgerSeal(ctx, d.ID)
	if errors.Is(err, pgx.ErrNoRows) {
		return httpapi.Reject(http.StatusNotFound, "找不到帳本或沒有存取權")
	}
	return err
}
