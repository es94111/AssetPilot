package backup

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"io"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
)

// 還原交易的期限、搜尋路徑與資料表鎖，以及把檢查過的陳述式送到資料庫。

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

// writable 確認資料庫可以寫入。唯讀可能是部署者刻意設定，也可能是雲端資料庫的空間用完了，
// 所以不代為改成可以寫入，在動手以前就說明。
func writable(ctx context.Context, tx pgx.Tx) error {
	var readOnly bool
	if err := tx.QueryRow(ctx, "SELECT current_setting('transaction_read_only')::boolean").Scan(&readOnly); err != nil {
		return err
	}
	if readOnly {
		return &InputError{Code: "database_read_only"}
	}
	return nil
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

func publicTables(names []string) string {
	list := make([]string, len(names))
	for i, name := range names {
		list[i] = "public." + ident(name)
	}
	return strings.Join(list, ", ")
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
