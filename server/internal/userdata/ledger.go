package userdata

import (
	"context"
	"net/http"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/attachments"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/invoices"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/ledger"
	"github.com/es94111/AssetPilot/server/internal/login"
)

// ledgerTables 是用 ledger_id 記下帳本的資料表。擁有者可能是使用者（例如報表排程），所以不在 ownedTables 的條件裡。
//
// 成員、邀請與帳本稽核由 financial_ledgers 的外鍵一起刪除。
// 新增資料表時漏掉的話，TestDeleteLedgerLeavesNothingBehind 會失敗。
var ledgerTables = []string{
	"report_schedules", "monthly_report_send_log", "line_expense_reminders", "line_bot_states",
	"reconciliation_items", "reconciliation_sessions", "mcp_transaction_idempotency",
}

// deleteLedger 是 DELETE /api/ledgers/{ledgerId}。無法復原，所以每次都要重新確認身分，並核對帳本名稱。
func (h handlers) deleteLedger(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	target, err := h.d.Ledger.Deletable(r.Context(), id, r.PathValue("ledgerId"))
	if err != nil {
		return nil, err
	}
	body := jsin.Read(r.Body, maxBody)
	confirm := jsin.Trim(jsin.String(body["confirmName"]))
	if confirm != jsin.Trim(target.Name) {
		return nil, wrongName()
	}
	verified, err := login.From(h.d).VerifyStepUpReauth(r, id, body)
	if err != nil {
		return nil, err
	}
	if !verified.OK {
		return nil, notVerified(verified)
	}
	removed, err := removeLedger(r.Context(), h.d, id, target, confirm)
	if err != nil {
		return nil, err
	}
	// 帳本自己的操作紀錄已經一起刪除，這一筆留在操作的人名下。
	id.Ledger = &auth.LedgerAccess{ID: target.ID, Role: auth.RoleOwner, Shared: true}
	h.d.Audit.SensitiveAction(r, id, "ledger.delete", "success", struct {
		Name         string `json:"ledger_name"`
		Transactions int64  `json:"deleted_count"`
		PhotosLeft
	}{removed.name, removed.transactions, photosLeft(removed.photos)})
	return httpapi.JSON(http.StatusOK, map[string]bool{"success": true})
}

func wrongName() error {
	return httpapi.Reject(http.StatusBadRequest, "請輸入正確的帳本名稱以確認刪除")
}

type removedLedger struct {
	name         string
	transactions int64
	photos       attachments.Purged
}

// removeLedger 在同一個交易刪除一本共用帳本的所有資料，提交後才刪照片實體檔。
//
// 鎖的順序是帳本、各領域、登入、再等進行中的寫入，見 ledger.Deletable。
func removeLedger(ctx context.Context, d *core.Deps, id auth.Identity, target ledger.Deletable, confirm string) (removedLedger, error) {
	var out removedLedger
	var photos []attachments.Row
	if _, err := d.Ledger.EnsurePersonal(ctx, id.ActorID); err != nil { // 今天寄過的邀請要留在那裡，見下面
		return out, err
	}
	err := d.Store.InTx(ctx, func(tx pgx.Tx) error {
		if err := target.Hold(ctx, tx, id); err != nil {
			return err
		}
		if confirm != jsin.Trim(target.Name) { // 確認身分的期間剛好改了名字
			return wrongName()
		}
		if err := lockOwner(ctx, tx, target.DataOwnerID); err != nil {
			return err
		}
		if err := invoices.LockAllTransactionDeletion(ctx, tx, target.DataOwnerID); err != nil {
			return err
		}
		// 等鎖的期間本人可能已經復原帳號，被撤銷的登入不能刪除。
		if err := auth.HoldLogin(ctx, tx, id); err != nil {
			return err
		}
		if err := target.Seal(ctx, tx); err != nil {
			return err
		}
		q := dbq.New(tx)
		var err error
		if out.transactions, err = q.UserDataTransactionCount(ctx, target.DataOwnerID); err != nil {
			return err
		}
		if photos, err = attachments.ForUser(ctx, tx, target.DataOwnerID); err != nil {
			return err
		}
		var batch pgx.Batch
		for _, table := range ledgerTables {
			batch.Queue("DELETE FROM "+pgx.Identifier{table}.Sanitize()+" WHERE ledger_id = $1", target.ID)
		}
		for _, table := range ownedTables {
			batch.Queue("DELETE FROM "+pgx.Identifier{table}.Sanitize()+" WHERE user_id = $1", target.DataOwnerID)
		}
		if err := tx.SendBatch(ctx, &batch).Close(); err != nil {
			return err
		}
		now := d.Now()
		if err := q.UserDataKeepRecentInvitations(ctx, dbq.UserDataKeepRecentInvitationsParams{
			NowMs: now.UnixMilli(), LedgerID: target.ID, Since: now.Add(-24 * time.Hour).UnixMilli(), OwnerID: id.ActorID,
		}); err != nil {
			return err
		}
		return q.UserDataDeleteLedger(ctx, target.ID)
	})
	if err != nil {
		return removedLedger{}, err
	}
	out.name = target.Name
	out.photos = attachments.From(d).PurgeUserFiles(ctx, target.DataOwnerID, photos)
	return out, nil
}
