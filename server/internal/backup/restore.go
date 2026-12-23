package backup

import (
	"bufio"
	"bytes"
	"context"
	"errors"
	"io"
	"slices"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

const (
	// restoreLock 和 Node 的 DATABASE_RESTORE_LOCK 相同，過渡期兩邊才不會同時還原或備份。
	restoreLock = "assetpilot:database-restore"
	applyBatch  = 1 << 20
	// tableLockWait 是等其他交易結束的上限。超過就放棄還原，不讓整個網站一直等。
	tableLockWait = "30s"
)

// RestoreSQL 對應 restorePostgresBackupSql：全部成功，或完全不變。
//
// 內容不合格是 *ValidationError 或 *LimitError，執行途中失敗是 *TransactionError。
// BeforeApply 的錯誤原樣回傳。成功後會清掉金鑰快取與舊的資料庫連線。
//
// 和 Node 不同的是先鎖住所有資料表，BeforeApply 和還原在同一個交易。Node 還原時整個程式都停住，
// Go 不會；不先鎖住，回復副本完成後、還原開始前存進來的資料會兩邊都找不到。資料表鎖對 Node 程序也有效。
// 期間需要登入的 API 回 503，結束後重新檢查資料庫結構與金鑰環才恢復。
func (s *Service) RestoreSQL(ctx context.Context, src SQLSource, o RestoreOptions) error {
	created, err := inspect(src)
	if err != nil {
		return err
	}
	if s.d.Pause != nil {
		// 其他請求立刻得到 503，不會排在資料表鎖後面，等還原完再寫進新的資料庫。
		resume := s.d.Pause()
		defer func() { resume(context.WithoutCancel(ctx)) }()
	}
	for attempt := 1; ; attempt++ {
		err = s.restore(ctx, src, created, o)
		// 等待資料表鎖時遇到死結，還沒有動到任何東西，可以重來。
		if !errors.Is(err, errTablesBusy) || attempt == 3 {
			break
		}
	}
	var failed *TransactionError
	if err == nil || errors.As(err, &failed) && !failed.RolledBack {
		// 資料表已經重建，舊連線記住的查詢計畫不能再用。
		s.d.Store.Pool.Reset()
		if keys, ok := s.d.Keys.(interface{ ClearCache() }); ok {
			keys.ClearCache()
		}
	}
	return err
}

var errTablesBusy = errors.New("等不到所有資料表的鎖")

func (s *Service) restore(ctx context.Context, src SQLSource, created []string, o RestoreOptions) error {
	tx, err := s.d.Store.Pool.Begin(ctx)
	if err != nil {
		return &TransactionError{RolledBack: true, Err: err}
	}
	defer func() {
		// 還沒送出 COMMIT 就失敗，資料庫一定會還原，連線中斷時也一樣。
		ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), 10*time.Second)
		defer cancel()
		_ = tx.Rollback(ctx)
	}()
	if err := lockTables(ctx, tx); err != nil {
		return &TransactionError{RolledBack: true, Err: err}
	}
	if o.BeforeApply != nil {
		if err := o.BeforeApply(ctx, tx, created); err != nil {
			return err
		}
	}
	if err := apply(ctx, tx, src, created, o.DropIntroducedTables); err != nil {
		return &TransactionError{RolledBack: true, Err: err}
	}
	if !config.NodeBehind(s.d.Env) {
		// 沒有 Node 會在重新啟動時補齊舊備份缺少的結構。還原完才發現不符，需要登入的功能就全部停用，
		// 連重新還原都做不到，所以先確認才提交。
		if err := store.VerifySchemaIn(ctx, tx); err != nil {
			return &TransactionError{RolledBack: true, Err: err}
		}
	}
	if err := tx.Commit(ctx); err != nil {
		// 資料庫明確拒絕才確定沒有寫入。連線中斷時可能已經完成，結果不明。
		var refused *pgconn.PgError
		rolledBack := errors.Is(err, pgx.ErrTxCommitRollback) || errors.As(err, &refused) && !store.IsUnavailable(err)
		return &TransactionError{RolledBack: rolledBack, Err: err}
	}
	return nil
}

func lockTables(ctx context.Context, tx pgx.Tx) error {
	tables, err := backupTables(ctx, tx)
	if err != nil || len(tables) == 0 {
		return err
	}
	if _, err := tx.Exec(ctx, "SET LOCAL statement_timeout = 0"); err != nil {
		return err
	}
	if _, err := tx.Exec(ctx, "SET LOCAL lock_timeout = '"+tableLockWait+"'"); err != nil {
		return err
	}
	if _, err := tx.Exec(ctx, "LOCK TABLE "+idents(tables)+" IN ACCESS EXCLUSIVE MODE"); err != nil {
		var pg *pgconn.PgError
		if errors.As(err, &pg) && (pg.Code == "40P01" || pg.Code == "42P01") { // 死結，或列出後才被刪除
			return errors.Join(errTablesBusy, err)
		}
		return err
	}
	_, err = tx.Exec(ctx, "SET LOCAL lock_timeout = 0")
	return err
}

// inspect 檢查整份備份，不碰資料庫。回傳備份會建立的資料表。
func inspect(src SQLSource) ([]string, error) {
	r, err := src()
	if err != nil {
		return nil, err
	}
	defer func() { _ = r.Close() }()
	b := bufio.NewReader(r)
	if ok, err := hasBackupHeader(b); err != nil {
		return nil, err
	} else if !ok {
		return nil, &ValidationError{"檔案不是 AssetPilot PostgreSQL SQL 備份"}
	}
	check := newChecker(nil)
	if _, err := io.Copy(check, b); err != nil {
		return nil, err
	}
	return check.created, check.finish()
}

// hasBackupHeader 對應 isAssetPilotPostgresBackup，會略過開頭的空白與 BOM。
func hasBackupHeader(b *bufio.Reader) (bool, error) {
	for {
		c, _, err := b.ReadRune()
		if errors.Is(err, io.EOF) {
			return false, nil
		}
		if err != nil {
			return false, err
		}
		if !textx.IsSpace(c) {
			break
		}
	}
	if err := b.UnreadRune(); err != nil {
		return false, err
	}
	head, err := b.Peek(len(backupHeader))
	if err != nil && !errors.Is(err, io.EOF) {
		return false, err
	}
	return string(head) == backupHeader, nil
}

// apply 在交易裡執行備份的內容，並補齊舊備份缺少的結構。
func apply(ctx context.Context, tx pgx.Tx, src SQLSource, created, introduced []string) error {
	bookkeeping := true
	for _, name := range []string{"users", "transactions", "categories", "user_settings"} {
		bookkeeping = bookkeeping && slices.Contains(created, name)
	}
	if bookkeeping {
		// 舊備份沒有發票。目前的發票屬於要被換掉的資料，不能留下來。
		for _, name := range store.InvoiceTables {
			if !slices.Contains(created, name) && !slices.Contains(introduced, name) {
				introduced = append(introduced[:len(introduced):len(introduced)], name)
			}
		}
	}
	for _, name := range introduced {
		if _, err := tx.Exec(ctx, `DROP TABLE IF EXISTS "public".`+ident(name)+" CASCADE"); err != nil {
			return err
		}
	}
	if err := run(ctx, tx, src); err != nil {
		return err
	}
	var exists bool
	if err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM information_schema.columns
		WHERE table_schema = current_schema() AND table_name = 'report_schedules' AND column_name = 'notify_email')`).Scan(&exists); err != nil {
		return err
	}
	if exists {
		if err := store.DisableReportsWithoutEmail(ctx, tx); err != nil {
			return err
		}
	}
	if err := tx.QueryRow(ctx, `SELECT to_regclass('users') IS NOT NULL AND to_regclass('financial_ledgers') IS NOT NULL
		AND NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid = to_regclass('users') AND tgname = 'protect_shared_ledger_owner')`).Scan(&exists); err != nil {
		return err
	}
	if exists {
		if err := store.EnsureSharedLedgerOwnerProtection(ctx, tx); err != nil {
			return err
		}
	}
	if bookkeeping {
		return store.EnsureInvoiceSchema(ctx, tx)
	}
	return nil
}

// run 逐批執行備份的陳述式。再檢查一次，執行的才一定是檢查過的內容。
func run(ctx context.Context, tx pgx.Tx, src SQLSource) error {
	r, err := src()
	if err != nil {
		return err
	}
	defer func() { _ = r.Close() }()
	var batch bytes.Buffer
	flush := func() error {
		if batch.Len() == 0 {
			return nil
		}
		err := tx.Conn().PgConn().Exec(ctx, batch.String()).Close()
		batch.Reset()
		return err
	}
	check := newChecker(func(statement []byte) error {
		batch.Write(statement)
		batch.WriteString(";\n")
		if batch.Len() < applyBatch {
			return nil
		}
		return flush()
	})
	if _, err := io.Copy(check, r); err != nil {
		return err
	}
	if err := check.finish(); err != nil {
		return err
	}
	return flush()
}

// WithRestoreLock 對應 withDatabaseRestoreLock。另一個還原、備份或照片批次處理正在執行時，
// 回傳代碼為 restore_in_progress 的 *InputError。
//
// 鎖用自己的連線持有，涵蓋還原和失敗後的回復。
func (s *Service) WithRestoreLock(ctx context.Context, run func(context.Context) error) error {
	conn, err := store.OpenDirect(ctx, s.d.Env)
	if err != nil {
		return err
	}
	defer func() {
		ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), 5*time.Second)
		defer cancel()
		_ = conn.Close(ctx) // 結束連線就會放開鎖
	}()
	tx, err := conn.Begin(ctx)
	if err != nil {
		return err
	}
	var locked bool
	if err := tx.QueryRow(ctx, "SELECT pg_try_advisory_xact_lock(hashtextextended($1, 0))", restoreLock).Scan(&locked); err != nil {
		return err
	}
	if !locked {
		return &InputError{RestoreInProgress}
	}
	return run(ctx)
}

// isLegacySQL 判斷上傳的檔案是不是舊版的 .sql 備份。
func isLegacySQL(src SQLSource) (bool, error) {
	r, err := src()
	if err != nil {
		return false, err
	}
	defer func() { _ = r.Close() }()
	return hasBackupHeader(bufio.NewReader(io.LimitReader(r, maxRestoreBytes)))
}
