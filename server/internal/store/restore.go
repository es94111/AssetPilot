package store

import (
	"context"
	"errors"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"

	"github.com/es94111/AssetPilot/server/db"
)

// 這個檔案的函式在 Node 是啟動升級的一部分，但還原舊備份時（lib/postgresBackup.ts）
// 也會在同一個交易裡呼叫，所以一併移植。

// LaterTables 是舊備份可能沒有的資料表，順序是先子表再母表。前三張對應 INVOICE_TABLES，
// 之後是 db.Upgrades 新增的。
var LaterTables = []string{"expense_invoice_items", "expense_invoices", "invos_connections", "push_devices", "apple_grants", "apple_grant_flights"}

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

// ForgetPhones 清空手機通知的登記。備份裡已經登出的登入會變回有效，手機也可能換了人用，
// 照著備份送會通知到別人。App 下次打開就會重新登記。
func ForgetPhones(ctx context.Context, tx pgx.Tx) error {
	var exists bool
	if err := tx.QueryRow(ctx, "SELECT to_regclass('public.push_devices') IS NOT NULL").Scan(&exists); err != nil || !exists {
		return err
	}
	_, err := tx.Exec(ctx, "DELETE FROM public.push_devices")
	return err
}

// ApplyUpgrades 補上備份建立之後才新增的欄位與資料表。備份連要修改的資料表都沒有時略過那一版，
// 留給 VerifySchemaIn 列出缺少什麼。
func ApplyUpgrades(ctx context.Context, tx pgx.Tx) error {
	const undefinedTable = "42P01"
	for _, sql := range db.Upgrades {
		err := pgx.BeginFunc(ctx, tx, func(tx pgx.Tx) error {
			_, err := tx.Exec(ctx, sql)
			return err
		})
		var refused *pgconn.PgError
		if err != nil && (!errors.As(err, &refused) || refused.Code != undefinedTable) {
			return err
		}
	}
	return nil
}
