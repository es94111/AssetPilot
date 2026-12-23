package userdata

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"net/http"
	"slices"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/attachments"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/store"
)

// ownedTables 對應 USER_OWNED_DELETE_STATEMENTS：有 user_id 欄位、整列屬於這個人的資料表，照順序刪除。
//
// 沒有列在這裡的，由 users 的外鍵一起刪除，或在 deleteRows 另外處理。
// 新增資料表時漏掉的話，TestDeleteLeavesNothingBehind 會失敗。
var ownedTables = []string{
	"expense_invoice_items", "expense_invoices", "invos_connections",
	"transactions", "accounts", "categories", "budgets", "recurring", "deleted_defaults",
	"recurring_suggestion_dismissals", "credit_card_repayment_summaries", "savings_goals", "repayment_plans",
	"stocks", "stock_transactions", "stock_dividends", "stock_recurring", "stock_settings",
	"exchange_rates", "exchange_rate_settings",
	"user_settings", "monthly_report_send_log", "report_schedules", "line_expense_reminders", "line_bot_states",
	"web_push_subscriptions", "web_push_send_log",
	"passkey_credentials", "account_recovery_codes", "account_recovery_sessions", "login_sessions",
	"transaction_attachments", "transaction_tag_links", "transaction_tags", "user_photo_keys",
	"login_audit_logs", "data_operation_audit_log",
	"mcp_oauth_authorization_codes", "mcp_oauth_tokens", "mcp_credentials", "mcp_oauth_connections", "mcp_transaction_idempotency",
	"reconciliation_items", "reconciliation_sessions", "reconciliation_import_profiles",
	// Node 漏刪下面三張，會留下 API Token 的雜湊、Webhook 網址，以及送出過的交易內容。
	"webhook_deliveries", "webhook_subscriptions", "api_tokens",
}

// DeleteUser 對應 deleteUserCompletely：在同一個交易刪除一個人的所有資料，提交後才刪照片實體檔。
//
// check 在上鎖並讀到使用者之後執行，回傳錯誤就什麼都不刪。使用者不存在時回 404，
// 還擁有共用帳本時回 409。回傳刪除前的使用者資料，給呼叫端寫稽核。
func DeleteUser(ctx context.Context, d *core.Deps, userID string, check func(pgx.Tx, dbq.AdminUserRow) error) (dbq.AdminUserRow, error) {
	var user dbq.AdminUserRow
	var photos []attachments.Row
	err := d.Store.InTx(ctx, func(tx pgx.Tx) error {
		if err := LockAdmins(ctx, tx); err != nil {
			return err
		}
		var err error
		user, err = dbq.New(tx).AdminUser(ctx, userID)
		if errors.Is(err, pgx.ErrNoRows) {
			return httpapi.Reject(http.StatusNotFound, "使用者不存在")
		}
		if err != nil {
			return err
		}
		if err := check(tx, user); err != nil {
			return err
		}
		photos, err = deleteRows(ctx, tx, user)
		return err
	})
	if err != nil {
		return dbq.AdminUserRow{}, err
	}
	// 資料已經刪除，使用者離開也要把照片刪完。刪不掉的由 attachments 留下紀錄。
	attachments.From(d).PurgeUserFiles(context.WithoutCancel(ctx), userID, photos)
	return user, nil
}

func deleteRows(ctx context.Context, tx pgx.Tx, user dbq.AdminUserRow) ([]attachments.Row, error) {
	q := dbq.New(tx)
	if err := lockOwner(ctx, tx, user.ID); err != nil {
		return nil, err
	}
	// 對應 lockInvoiceTransactionDeletion：先依 id 鎖住所有交易，再拿發票的鎖。
	if err := q.UserDataLockTransactions(ctx, user.ID); err != nil {
		return nil, err
	}
	if err := store.LockOwner(ctx, tx, "expense-invoices", user.ID); err != nil {
		return nil, err
	}
	// 建立帳本會先鎖住使用者。拿到之後，就不會再有新的帳本登記到這個人名下。
	if err := q.UserDataLockUser(ctx, user.ID); err != nil {
		return nil, err
	}
	shared, err := q.UserDataOwnsSharedLedger(ctx, user.ID)
	if err != nil {
		return nil, err
	}
	if shared {
		return nil, httpapi.Reject(http.StatusConflict, "請先將共享帳本移交給其他成員，再刪除帳號")
	}
	photos, err := attachments.ForUser(ctx, tx, user.ID)
	if err != nil {
		return nil, err
	}

	var batch pgx.Batch
	for _, table := range ownedTables {
		batch.Queue("DELETE FROM "+pgx.Identifier{table}.Sanitize()+" WHERE user_id = $1", user.ID)
	}
	if err := tx.SendBatch(ctx, &batch).Close(); err != nil {
		return nil, err
	}
	// 失敗的登入嘗試保留給風險控管，改成不能辨識本人的雜湊。
	sum := sha256.Sum256([]byte(auth.NormalizeEmail(user.Email)))
	hashed := hex.EncodeToString(sum[:])
	if err := q.UserDataAnonymizeAttempts(ctx, dbq.UserDataAnonymizeAttemptsParams{HashedEmail: hashed, UserID: user.ID}); err != nil {
		return nil, err
	}
	if err := q.UserDataDeleteAttempts(ctx, user.ID); err != nil {
		return nil, err
	}
	if err := removeReportTarget(ctx, q, user.ID); err != nil {
		return nil, err
	}
	if err := q.UserDataDeleteLedgers(ctx, user.ID); err != nil {
		return nil, err
	}
	return photos, q.UserDataDeleteUser(ctx, user.ID)
}

// lockOwner 依規定的順序取得各領域的寫入鎖，等進行中的寫入先完成。
func lockOwner(ctx context.Context, tx pgx.Tx, ownerID string) error {
	for _, domain := range []string{"accounts", "categories", "recurring", "transactions", "stocks"} {
		if err := store.LockOwner(ctx, tx, domain, ownerID); err != nil {
			return err
		}
	}
	return nil
}

// removeReportTarget 對應 removeFromReportScheduleTargets。格式異常時不更動，避免破壞原本的值。
func removeReportTarget(ctx context.Context, q *dbq.Queries, userID string) error {
	raw, err := q.UserDataReportTargets(ctx)
	if errors.Is(err, pgx.ErrNoRows) || err == nil && raw == nil {
		return nil
	}
	if err != nil {
		return err
	}
	var targets []string
	if json.Unmarshal([]byte(*raw), &targets) != nil || !slices.Contains(targets, userID) {
		return nil
	}
	targets = slices.DeleteFunc(targets, func(id string) bool { return id == "" || id == userID })
	next, err := json.Marshal(targets)
	if err != nil {
		return err
	}
	return q.UserDataSetReportTargets(ctx, string(next))
}
