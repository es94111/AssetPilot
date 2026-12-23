package backup

import (
	"bufio"
	"bytes"
	"context"
	"errors"
	"fmt"
	"io"
	"slices"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"

	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

const (
	// restoreLock 和 Node 的 DATABASE_RESTORE_LOCK 相同，過渡期兩邊才不會同時還原或備份。
	restoreLock = "assetpilot:database-restore"
	applyBatch  = 1 << 20
	rowBatch    = 256 << 10
	// tableLockWait 是等其他交易結束的上限。超過就放棄還原，不讓整個網站一直等。
	tableLockWait = 30 * time.Second
	// restoreLimit 是一次還原的總期限。最大的備份約十幾秒，超過這麼久一定有問題，網站不能一直停用。
	restoreLimit = 30 * time.Minute
)

// RestoreSQL 對應 restorePostgresBackupSql：全部成功，或完全不變。
//
// 內容不合格是 *ValidationError 或 *LimitError，執行途中失敗是 *TransactionError。能執行但結果會讓網站
// 無法使用時，*TransactionError 裡面是 *RefusedError。BeforeApply 的錯誤原樣回傳。
// 成功後會清掉金鑰快取與舊的資料庫連線。
//
// 和 Node 不同的是先鎖住所有資料表，BeforeApply 和還原在同一個交易。Node 還原時整個程式都停住，
// Go 不會；不先鎖住，回復副本完成後、還原開始前存進來的資料會兩邊都找不到。資料表鎖對 Node 程序也有效。
// 期間需要登入的 API 回 503，結束後重新檢查資料庫結構與金鑰環才恢復。
func (s *Service) RestoreSQL(ctx context.Context, src SQLSource, o RestoreOptions) error {
	created, err := inspect(src)
	if err != nil {
		return err
	}
	defer s.pause(ctx)()
	return s.replace(ctx, src, created, o)
}

// pause 讓其他請求立刻得到 503，不會排在資料表鎖後面，等還原完再寫進新的資料庫。
func (s *Service) pause(ctx context.Context) (resume func()) {
	if s.d.Pause == nil {
		return func() {}
	}
	next := s.d.Pause()
	return func() { next(context.WithoutCancel(ctx)) }
}

// replace 執行已經檢查過的備份，呼叫前要先 pause。
func (s *Service) replace(ctx context.Context, src SQLSource, created []string, o RestoreOptions) error {
	var err error
	for attempt := 1; ; attempt++ {
		err = s.restore(ctx, src, created, o)
		// 等待資料表鎖時遇到死結，還沒有動到任何東西，可以重來。
		if !errors.Is(err, errTablesChanged) || attempt == 3 {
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

var (
	errTablesBusy    = errors.New("等不到所有資料表的鎖")
	errTablesChanged = fmt.Errorf("%w，可以重試", errTablesBusy)
)

func (s *Service) restore(parent context.Context, src SQLSource, created []string, o RestoreOptions) error {
	// 資料庫自己先停下，這裡多等一下才中斷連線，才拿得到原因。COMMIT 不受期限影響。
	ctx, cancel := context.WithTimeout(parent, s.restoreLimit+stopGrace)
	defer cancel()
	undone := func(err error) error {
		if remaining(ctx) <= 0 && parent.Err() == nil {
			err = &RefusedError{fmt.Sprintf("這份備份在 %s內沒有還原完成，所以取消了。原因可能是備份裡有計算太久的檢查條件或索引，或資料庫太忙。請確認備份的來源，或在資料庫較空閒時再試一次。", limitText(s.restoreLimit)), err}
		}
		return &TransactionError{RolledBack: true, Err: err}
	}
	tx, err := s.d.Store.Pool.Begin(ctx)
	if err != nil {
		return undone(err)
	}
	defer func() {
		// 還沒送出 COMMIT 就失敗，資料庫一定會還原，連線中斷時也一樣。
		ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), 10*time.Second)
		defer cancel()
		_ = tx.Rollback(ctx)
	}()
	for _, setting := range []string{
		// 資料庫設成 off 時，字串裡的反斜線有特殊意義，檢查時看到的和實際執行的就不一樣。
		"standard_conforming_strings = on",
		"idle_in_transaction_session_timeout = 0",
	} {
		if _, err := tx.Exec(ctx, "SET LOCAL "+setting); err != nil {
			return undone(err)
		}
	}
	if err := noticeDisconnect(ctx, tx); err != nil {
		return undone(err)
	}
	if err := limitStatement(ctx, tx); err != nil {
		return undone(err)
	}
	if err := lockTables(ctx, tx, s.lockWait); err != nil {
		return undone(err)
	}
	if o.BeforeApply != nil {
		if err := o.BeforeApply(ctx, tx, created); err != nil {
			if remaining(ctx) <= 0 {
				return undone(err)
			}
			return err
		}
		if err := limitStatement(ctx, tx); err != nil { // 匯出副本時會取消期限
			return undone(err)
		}
	}
	// 執行備份時，沒有寫 schema 的函式、型別與運算子只會找到系統內建的，資料表則逐一補上 public。
	// 每一段都明確設定：部署者可能改過 search_path，也可能有和登入帳號同名的 schema。
	if err := searchPath(ctx, tx, "pg_catalog"); err != nil {
		return undone(err)
	}
	access, err := readAccess(ctx, tx)
	if err != nil {
		return undone(err)
	}
	attached, err := dependents(ctx, tx)
	if err != nil {
		return undone(err)
	}
	if err := apply(ctx, tx, src, created, o.DropIntroducedTables); err != nil {
		return undone(err)
	}
	if err := searchPath(ctx, tx, "pg_catalog"); err != nil { // 和讀取政策時相同
		return undone(err)
	}
	if err := restoreAccess(ctx, tx, access); err != nil {
		return undone(err)
	}
	if err := searchPath(ctx, tx, "public"); err != nil {
		return undone(err)
	}
	adopt, err := s.verifyResult(ctx, tx, attached, created)
	if err != nil {
		return undone(err)
	}
	var xid string
	if err := tx.QueryRow(ctx, "SELECT pg_current_xact_id()::text").Scan(&xid); err != nil {
		return undone(err)
	}
	if err := tx.Commit(parent); err != nil {
		// 資料庫明確拒絕才確定沒有寫入。連線中斷時可能已經完成，要再問一次。
		var refused *pgconn.PgError
		rolledBack := errors.Is(err, pgx.ErrTxCommitRollback) || errors.As(err, &refused) && !store.IsUnavailable(err)
		if !rolledBack {
			committed, known := s.outcome(parent, xid)
			if committed {
				adopt()
				return nil
			}
			rolledBack = known
		}
		return &TransactionError{RolledBack: rolledBack, Err: err}
	}
	adopt()
	return nil
}

// confirmWait 是 COMMIT 的回覆遺失時，等資料庫恢復連線來確認結果的上限。
const confirmWait = 30 * time.Second

// outcome 問資料庫一筆交易有沒有成功。連不上時 known 是 false，結果仍然不明。
func (s *Service) outcome(ctx context.Context, xid string) (committed, known bool) {
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), s.confirmWait)
	defer cancel()
	for ctx.Err() == nil {
		var status *string
		err := s.d.Store.Pool.QueryRow(ctx, "SELECT pg_xact_status($1::xid8)", xid).Scan(&status)
		if err == nil && status != nil && *status != "in progress" {
			return *status == "committed", true
		}
		select {
		case <-ctx.Done():
		case <-time.After(200 * time.Millisecond):
		}
	}
	return false, false
}

// verifyResult 在提交之前確認還原後的網站能用。還原完才發現不行，需要登入的功能就全部停用，
// 連重新還原都做不到。
func (s *Service) verifyResult(ctx context.Context, tx pgx.Tx, attached []dependent, created []string) (adopt func(), err error) {
	if err := store.VerifySchemaIn(ctx, tx); err != nil {
		var schema *store.SchemaError
		if errors.As(err, &schema) {
			return nil, &RefusedError{"這份備份的版本較舊，資料庫結構和目前版本不同。請先用建立這份備份的 AssetPilot 版本還原，再升級到目前版本。", err}
		}
		return nil, err
	}
	lost, err := lostDependents(ctx, tx, attached, created)
	if err != nil {
		return nil, err
	}
	if len(lost) > 0 {
		return nil, &RefusedError{"還原會刪掉另外加在資料庫裡的" + strings.Join(lost, "、") + "。請先自行刪除它們，還原後再重新建立。", nil}
	}
	keys, ok := s.d.Keys.(interface {
		VerifyRestored(context.Context, pgx.Tx) (func(), error)
	})
	if !ok {
		return func() {}, nil
	}
	adopt, err = keys.VerifyRestored(ctx, tx)
	switch {
	case errors.Is(err, keyring.ErrRootKEKMismatch):
		return nil, &RefusedError{"這份備份的金鑰環是用另一把根金鑰保護的，目前的根金鑰解不開，還原後所有人都無法登入。" +
			"請把 KEYRING_ROOT_KEK 設成建立備份時的值（使用 OpenBao 時要連到當時的 Transit 金鑰），重新啟動後再還原一次。要換成新的根金鑰，請改用搬遷包（.apm）。", err}
	case err != nil && !store.IsUnavailable(err):
		return nil, &RefusedError{"無法確認這份備份的金鑰環能不能使用。請檢查 KEYRING_ROOT_KEK 或 OpenBao 的設定與連線，再還原一次。", err}
	}
	return adopt, err
}

func publicTables(names []string) string {
	list := make([]string, len(names))
	for i, name := range names {
		list[i] = "public." + ident(name)
	}
	return strings.Join(list, ", ")
}

// stopGrace 是資料庫的期限到了之後，多等多久才中斷連線。
const stopGrace = 10 * time.Second

// remaining 是還原還剩多少時間，不含 stopGrace。
func remaining(ctx context.Context) time.Duration {
	at, ok := ctx.Deadline()
	if !ok {
		return restoreLimit
	}
	return time.Until(at) - stopGrace
}

func limitText(d time.Duration) string {
	if d < time.Minute {
		return fmt.Sprintf("%d 秒", int(d.Seconds()))
	}
	return fmt.Sprintf("%d 分鐘", int(d.Minutes()))
}

// limitStatement 讓之後每一句最多執行到總期限為止。
func limitStatement(ctx context.Context, tx pgx.Tx) error {
	_, err := tx.Exec(ctx, fmt.Sprintf("SET LOCAL statement_timeout = %d", max(remaining(ctx).Milliseconds(), 1)))
	return err
}

// noticeDisconnect 讓資料庫每 5 秒確認一次連線還在。程式被強制結束時，資料庫才會放棄還沒算完的那一句，
// 放開所有資料表。PostgreSQL 13 以前和少數平台不支援，略過即可。
func noticeDisconnect(ctx context.Context, tx pgx.Tx) error {
	err := pgx.BeginFunc(ctx, tx, func(inner pgx.Tx) error {
		_, err := inner.Exec(ctx, "SET LOCAL client_connection_check_interval = '5s'")
		return err
	})
	if _, unsupported := errors.AsType[*pgconn.PgError](err); unsupported {
		return nil
	}
	return err
}

// searchPath 換掉這個交易的搜尋路徑。pg_temp 放在最後，暫存資料表才不會排在前面。
func searchPath(ctx context.Context, tx pgx.Tx, schema string) error {
	_, err := tx.Exec(ctx, "SET LOCAL search_path = "+schema+", pg_temp")
	return err
}

func lockTables(ctx context.Context, tx pgx.Tx, wait time.Duration) error {
	tables, err := backupTables(ctx, tx)
	if err != nil || len(tables) == 0 {
		return err
	}
	if _, err := tx.Exec(ctx, fmt.Sprintf("SET LOCAL lock_timeout = %d", wait.Milliseconds())); err != nil {
		return err
	}
	if _, err := tx.Exec(ctx, "LOCK TABLE "+publicTables(tables)+" IN ACCESS EXCLUSIVE MODE"); err != nil {
		var pg *pgconn.PgError
		if errors.As(err, &pg) {
			switch pg.Code {
			case "40P01", "42P01": // 死結，或列出後才被刪除
				return errors.Join(errTablesChanged, err)
			case "55P03":
				return errors.Join(errTablesBusy, err)
			}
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
	if _, err := io.Copy(check, plainReader{b}); err != nil {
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
	if err := searchPath(ctx, tx, "public"); err != nil {
		return err
	}
	if err := limitStatement(ctx, tx); err != nil {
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

// statementBatch 累積到一定大小再送出。
//
// 用擴充查詢協定，伺服器規定每次只能有一句，檢查有漏洞時也不能夾帶第二句。
type statementBatch struct {
	tx    pgx.Tx
	batch pgconn.Batch
	size  int
	rows  []byte // 還沒送出的資料列，已經併成一句
	head  []byte // 備份裡這些資料列共同的開頭，也就是資料表與欄位名稱
	ops   map[string]bool
}

// addRow 把同一張表連續的資料列併成一句，減少往返。內容都逐字檢查過，每一列就是一組括號。
func (b *statementBatch) addRow(ctx context.Context, st statement) error {
	head, row := st.text[:st.row], st.text[st.row:]
	if len(b.rows) > 0 && len(b.rows) < rowBatch && bytes.Equal(b.head, head) {
		b.rows = append(append(b.rows, ",\n"...), row...)
		return nil
	}
	if err := b.endRows(ctx); err != nil {
		return err
	}
	b.head = append(b.head[:0], head...)
	b.rows = append(append(b.rows, statement{text: head, names: st.names}.qualified(nil)...), row...)
	return nil
}

func (b *statementBatch) endRows(ctx context.Context) error {
	if len(b.rows) == 0 {
		return nil
	}
	rows := b.rows
	b.rows = b.rows[:0]
	return b.send(ctx, rows)
}

func (b *statementBatch) add(ctx context.Context, sql []byte) error {
	if err := b.endRows(ctx); err != nil {
		return err
	}
	return b.send(ctx, sql)
}

func (b *statementBatch) send(ctx context.Context, sql []byte) error {
	b.batch.ExecParams(string(sql), nil, nil, nil, nil)
	if b.size += len(sql); b.size < applyBatch {
		return nil
	}
	return b.exec(ctx)
}

func (b *statementBatch) flush(ctx context.Context) error {
	return errors.Join(b.endRows(ctx), b.exec(ctx))
}

func (b *statementBatch) exec(ctx context.Context) error {
	if b.size == 0 {
		return nil
	}
	if err := limitStatement(ctx, b.tx); err != nil {
		return err
	}
	err := b.tx.Conn().PgConn().ExecBatch(ctx, &b.batch).Close()
	b.batch, b.size = pgconn.Batch{}, 0
	return err
}

// run 執行備份的陳述式。再檢查一次，執行的才一定是檢查過的內容。
//
// 外部鍵留到最後：較舊的匯出程式依名稱排序，可能排在它要用到的唯一限制前面。
func run(ctx context.Context, tx pgx.Tx, src SQLSource) error {
	r, err := src()
	if err != nil {
		return err
	}
	defer func() { _ = r.Close() }()
	ops, err := strs(ctx, tx, `SELECT o.opcname::text FROM pg_opclass o WHERE o.opcnamespace = 'public'::regnamespace
		AND NOT EXISTS (SELECT 1 FROM pg_opclass c WHERE c.opcname = o.opcname AND c.opcnamespace = 'pg_catalog'::regnamespace)`)
	if err != nil {
		return err
	}
	batch := &statementBatch{tx: tx, ops: map[string]bool{}}
	for _, name := range ops {
		batch.ops[name] = true
	}
	var foreignKeys [][]byte
	check := newChecker(func(st statement) error {
		switch st.kind {
		case kindInsert:
			return batch.addRow(ctx, st)
		case kindForeignKey:
			foreignKeys = append(foreignKeys, st.qualified(nil))
			return nil
		}
		return batch.add(ctx, st.qualified(batch.ops))
	})
	if _, err := io.Copy(check, plainReader{r}); err != nil {
		return err
	}
	if err := check.finish(); err != nil {
		return err
	}
	for _, sql := range foreignKeys {
		if err := batch.add(ctx, sql); err != nil {
			return err
		}
	}
	return batch.flush(ctx)
}

// errLockLost 是 WithRestoreLock 取消 ctx 的原因。
var errLockLost = errors.New("持有還原鎖的資料庫連線中斷")

// WithRestoreLock 對應 withDatabaseRestoreLock。另一個還原、備份或照片批次處理正在執行時，
// 回傳代碼為 restore_in_progress 的 *InputError。
//
// 鎖用自己的連線持有，涵蓋還原和失敗後的回復。連線中斷代表鎖已經放開，別的程式可以開始，
// 所以會立刻取消 run 收到的 ctx。run 要用這個 ctx 做事，不能換成別的。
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
	if _, err := tx.Exec(ctx, "SET LOCAL idle_in_transaction_session_timeout = 0"); err != nil {
		return err
	}
	var locked bool
	if err := tx.QueryRow(ctx, "SELECT pg_try_advisory_xact_lock(hashtextextended($1, 0))", restoreLock).Scan(&locked); err != nil {
		return err
	}
	if !locked {
		return &InputError{Code: RestoreInProgress}
	}
	held, cancel := context.WithCancelCause(ctx)
	defer cancel(nil)
	defer watch(held, conn, func() { cancel(errLockLost) })()
	err = run(held)
	if lost := context.Cause(held); err != nil && errors.Is(lost, errLockLost) {
		s.d.Log.Error("持有還原鎖的連線中斷，已停止進行中的工作", "event", "restore_lock_connection_failed", "err", err)
		return errors.Join(err, lost)
	}
	return err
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
