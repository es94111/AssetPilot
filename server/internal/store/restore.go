package store

import (
	"context"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/db"
)

// 這個檔案的函式在 Node 是啟動升級的一部分，但還原舊備份時（lib/postgresBackup.ts）
// 也會在同一個交易裡呼叫，所以一併移植。

// InvoiceTables 對應 INVOICE_TABLES，順序是先子表再母表。
var InvoiceTables = []string{"expense_invoice_items", "expense_invoices", "invos_connections"}

// DisableReportsWithoutEmail 停用沒有設定 Email 的報表排程。
func DisableReportsWithoutEmail(ctx context.Context, tx pgx.Tx) error {
	_, err := tx.Exec(ctx, "UPDATE report_schedules SET enabled = 0 WHERE enabled <> 0 AND notify_email = 0")
	return err
}

// EnsureSharedLedgerOwnerProtection 建立「共用帳本擁有者不能刪除」的觸發器。
func EnsureSharedLedgerOwnerProtection(ctx context.Context, tx pgx.Tx) error {
	_, err := tx.Exec(ctx, db.LedgerOwner)
	return err
}

// EnsureInvoiceSchema 補齊發票的資料表、函式與觸發器。
func EnsureInvoiceSchema(ctx context.Context, tx pgx.Tx) error {
	_, err := tx.Exec(ctx, db.Invoices)
	return err
}
