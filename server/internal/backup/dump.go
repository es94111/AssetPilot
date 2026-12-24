package backup

import (
	"bufio"
	"bytes"
	"context"
	"io"
	"math"
	"slices"
	"strconv"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/store"
)

// CreateSQL 對應 createPostgresBackupSql，邊讀資料庫邊寫到 w，不會整份放在記憶體。
// 回傳備份裡的資料表名稱。
func (s *Service) CreateSQL(ctx context.Context, w io.Writer, o SQLOptions) (tables []string, err error) {
	err = s.d.Store.ReadSnapshot(ctx, func(tx pgx.Tx) error {
		tables, err = dump(ctx, tx, w, s.d.Now(), o)
		return err
	})
	return tables, err
}

// dump 對應 buildPostgresBackupSql。所有查詢要看到同一個時間點，由呼叫端用快照交易或資料表鎖保證。
func dump(ctx context.Context, tx pgx.Tx, w io.Writer, now time.Time, o SQLOptions) ([]string, error) {
	if err := pin(ctx, tx); err != nil {
		return nil, err
	}
	// 強制套用資料列安全性時，查詢會默默少掉看不到的列。關掉之後改成直接失敗，和 pg_dump 相同。
	if _, err := tx.Exec(ctx, "SET LOCAL row_security = off"); err != nil {
		return nil, err
	}
	if err := searchPath(ctx, tx, "public"); err != nil {
		return nil, err
	}
	tables, err := backupTables(ctx, tx)
	if err != nil {
		return nil, err
	}
	if !o.LimitSize {
		return tables, writeDump(ctx, tx, w, tables, now, o.TransformRow)
	}
	// 用還原時的規則檢查自己的輸出，才不會留下還原不回來的備份。
	check := newChecker(nil)
	if err := writeDump(ctx, tx, io.MultiWriter(check, w), tables, now, o.TransformRow); err != nil {
		return nil, err
	}
	return tables, check.finish()
}

// backupTables 列出 public 的資料表。擴充功能自己的資料表由擴充功能重建，搬遷工具的紀錄不屬於資料，都不備份。
func backupTables(ctx context.Context, tx pgx.Tx) ([]string, error) {
	return strs(ctx, tx, `
		SELECT c.relname::text FROM pg_class c
		WHERE c.relnamespace = 'public'::regnamespace AND c.relkind IN ('r', 'p') AND NOT starts_with(c.relname, 'assetpilot_migration_')
		  AND NOT EXISTS (SELECT 1 FROM pg_depend d WHERE d.classid = 'pg_class'::regclass AND d.objid = c.oid AND d.deptype = 'e')
		ORDER BY c.relname`)
}

func strs(ctx context.Context, tx pgx.Tx, sql string, args ...any) ([]string, error) {
	rows, err := tx.Query(ctx, sql, args...)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, pgx.RowTo[string])
}

func ident(name string) string { return `"` + strings.ReplaceAll(name, `"`, `""`) + `"` }

func writeDump(ctx context.Context, tx pgx.Tx, dst io.Writer, names []string, now time.Time, transform func(*Row) bool) error {
	// 先確認每張表都能完整匯出，再開始寫。
	reasons, err := findUnsupported(ctx, tx)
	if err != nil {
		return err
	}
	tables := make([]*table, len(names))
	var rules schemaRules
	for i, name := range names {
		if tables[i], err = describe(ctx, tx, name); err != nil {
			return err
		}
		if len(reasons[name]) > 0 {
			continue
		}
		for _, statement := range tables[i].statements() {
			if _, err := rules.check([]byte(strings.TrimSuffix(statement, ";"))); err != nil {
				reasons[name] = []string{"不支援的型別、預設值、限制或索引"}
			}
		}
	}
	if err := unsupported(reasons); err != nil {
		return err
	}

	w := bufio.NewWriterSize(dst, 64<<10) // 寫入錯誤會保留到 Flush
	line := func(parts ...string) {
		for _, p := range parts {
			_, _ = w.WriteString(p)
		}
		_ = w.WriteByte('\n')
	}
	line(backupHeader)
	line("-- created_at: ", now.UTC().Format("2006-01-02T15:04:05.000Z"))
	line("BEGIN;")
	line()
	for _, table := range slices.Backward(names) {
		line("DROP TABLE IF EXISTS ", ident(table), " CASCADE;")
	}
	line()
	for _, t := range tables {
		line(t.create())
		if err := t.writeRows(ctx, tx, w, transform); err != nil {
			return err
		}
		line()
	}
	// 限制與索引等所有資料都寫入後才建立，資料表的順序就不影響還原。
	// 外部鍵要用到其他資料表的唯一限制或唯一索引，所以排在最後。
	line("-- constraints")
	for _, t := range tables {
		for _, c := range t.constraints {
			line(c)
		}
	}
	line("-- indexes")
	for _, t := range tables {
		for _, i := range t.indexes {
			line(i)
		}
	}
	for _, t := range tables {
		for _, k := range t.foreignKeys {
			line(k)
		}
	}
	line()
	line("COMMIT;")
	return w.Flush()
}

type column struct {
	Name, DataType, UDTName  string
	Length, Precision, Scale *int32
	Nullable                 string
	Default                  *string
	// Limited 是帶有長度或精確度的完整寫法，例如 bit(3)、time(3) without time zone。沒有限制時是 nil。
	Limited *string
}

type table struct {
	name                                           string
	columns                                        []column
	primaryKeys, constraints, indexes, foreignKeys []string
}

func describe(ctx context.Context, tx pgx.Tx, name string) (*table, error) {
	t, relation := &table{name: name}, "public."+ident(name)
	rows, err := tx.Query(ctx, `
		SELECT column_name::text, coalesce(data_type::text, ''), coalesce(udt_name::text, ''), character_maximum_length::int4,
		       numeric_precision::int4, numeric_scale::int4, is_nullable::text, column_default::text,
		       (SELECT format_type(a.atttypid, a.atttypmod) FROM pg_attribute a WHERE a.attrelid = to_regclass($2::text) AND a.attname = column_name AND a.atttypmod <> -1)
		FROM information_schema.columns
		WHERE table_schema = 'public' AND table_name = $1
		ORDER BY ordinal_position`, name, relation)
	if err != nil {
		return nil, err
	}
	if t.columns, err = pgx.CollectRows(rows, pgx.RowToStructByPos[column]); err != nil {
		return nil, err
	}
	if t.primaryKeys, err = strs(ctx, tx, `
		SELECT kcu.column_name::text
		FROM information_schema.table_constraints tc
		JOIN information_schema.key_column_usage kcu
		  ON tc.constraint_name = kcu.constraint_name AND tc.table_schema = kcu.table_schema AND tc.table_name = kcu.table_name
		WHERE tc.table_schema = 'public' AND tc.table_name = $1 AND tc.constraint_type = 'PRIMARY KEY'
		ORDER BY kcu.ordinal_position`, name); err != nil {
		return nil, err
	}
	add := `SELECT 'ADD CONSTRAINT "' || replace(conname, '"', '""') || '" ' || pg_get_constraintdef(c.oid) || ';'
		FROM pg_constraint c WHERE c.conrelid = to_regclass($1::text) AND c.contype = ANY ($2::text::"char"[]) ORDER BY conname`
	// PostgreSQL 18 起 NOT NULL 也算限制，已經寫在欄位上。
	if t.constraints, err = strs(ctx, tx, add, relation, "{c,u}"); err != nil {
		return nil, err
	}
	if t.foreignKeys, err = strs(ctx, tx, add, relation, "{f}"); err != nil {
		return nil, err
	}
	for _, list := range [][]string{t.constraints, t.foreignKeys} {
		for i, definition := range list {
			list[i] = "ALTER TABLE " + ident(name) + " " + definition
		}
	}
	t.indexes, err = strs(ctx, tx, `
		SELECT pg_get_indexdef(indexrelid) || ';'
		FROM pg_index
		WHERE indrelid = to_regclass($1::text) AND NOT indisprimary
		  AND NOT EXISTS (SELECT 1 FROM pg_constraint c WHERE c.conindid = pg_index.indexrelid AND c.contype IN ('p', 'u', 'x'))
		ORDER BY indexrelid::regclass::text`, relation)
	return t, err
}

// statements 是這張表全部的結構定義，資料列除外。
func (t *table) statements() []string {
	return slices.Concat([]string{t.create()}, t.constraints, t.indexes, t.foreignKeys)
}

// create 對應 createTableSql。
func (t *table) create() string {
	defs := make([]string, 0, len(t.columns)+1)
	for _, c := range t.columns {
		def := "  " + ident(c.Name) + " " + c.sqlType()
		if c.Nullable == "NO" {
			def += " NOT NULL"
		}
		if c.Default != nil && *c.Default != "" {
			def += " DEFAULT " + *c.Default
		}
		defs = append(defs, def)
	}
	if len(t.primaryKeys) > 0 {
		defs = append(defs, "  PRIMARY KEY ("+idents(t.primaryKeys)+")")
	}
	return "CREATE TABLE " + ident(t.name) + " (\n" + strings.Join(defs, ",\n") + "\n);"
}

func idents(names []string) string {
	quoted := make([]string, len(names))
	for i, name := range names {
		quoted[i] = ident(name)
	}
	return strings.Join(quoted, ", ")
}

// sqlType 對應 pgColumnType。
func (c column) sqlType() string {
	positive := func(n *int32) bool { return n != nil && *n != 0 }
	switch {
	case c.DataType == "character varying" && positive(c.Length):
		return "varchar(" + strconv.Itoa(int(*c.Length)) + ")"
	case c.DataType == "character" && positive(c.Length):
		return "char(" + strconv.Itoa(int(*c.Length)) + ")"
	case c.DataType == "character": // 沒有限制長度。寫成 character 會變成只有一個字元
		return "bpchar"
	case c.DataType == "numeric" && positive(c.Precision) && c.Scale != nil:
		return "numeric(" + strconv.Itoa(int(*c.Precision)) + "," + strconv.Itoa(int(*c.Scale)) + ")"
	case c.Limited != nil && !strings.Contains(c.DataType+c.UDTName, "interval"): // INTERVAL 的限制寫法很多，維持不寫
		return *c.Limited
	case c.DataType == "ARRAY":
		return strings.TrimPrefix(c.UDTName, "_") + "[]"
	case c.DataType != "":
		return c.DataType
	case c.UDTName != "":
		return c.UDTName
	}
	return "text"
}

// writeRows 寫出每一列。整數與布林和 Node 的寫法相同，其他型別都用 PostgreSQL 自己的文字格式加引號，
// 大數、高精度小數和時間才不會走樣。
func (t *table) writeRows(ctx context.Context, tx pgx.Tx, w *bufio.Writer, transform func(*Row) bool) error {
	names, kinds := make([]string, len(t.columns)), make([]string, len(t.columns))
	for i, c := range t.columns {
		names[i], kinds[i] = c.Name, c.DataType
	}
	columns := idents(names)
	prefix := "INSERT INTO " + ident(t.name) + " (" + columns + ") VALUES ("
	// 簡易查詢協定的結果都是文字，而且逐列從連線讀取，不會先收完整張表。
	rows, err := tx.Query(ctx, "SELECT "+columns+" FROM public."+ident(t.name), pgx.QueryExecModeSimpleProtocol)
	if err != nil {
		return err
	}
	defer rows.Close()
	row := Row{Table: t.name, Columns: names}
	for rows.Next() {
		values := rows.RawValues()
		if transform != nil {
			row.Values = values
			if !transform(&row) {
				continue
			}
		}
		_, _ = w.WriteString(prefix)
		for i, v := range values {
			if i > 0 {
				_, _ = w.WriteString(", ")
			}
			writeLiteral(w, kinds[i], v)
		}
		if _, err := w.WriteString(");\n"); err != nil {
			return err
		}
	}
	return rows.Err()
}

func writeLiteral(w *bufio.Writer, kind string, v []byte) {
	if v == nil {
		_, _ = w.WriteString("NULL")
		return
	}
	switch kind {
	case "bigint", "integer", "smallint":
		_, _ = w.Write(v)
		return
	case "double precision": // 從 SQLite 搬來的資料庫，整數欄位都是這個型別
		if f, err := strconv.ParseFloat(string(v), 64); err == nil && !math.IsNaN(f) && !math.IsInf(f, 0) {
			_, _ = w.Write(store.JSNumber(f))
			return
		}
	case "boolean":
		if bytes.Equal(v, []byte("t")) {
			_, _ = w.WriteString("TRUE")
		} else {
			_, _ = w.WriteString("FALSE")
		}
		return
	}
	_ = w.WriteByte('\'')
	for {
		i := bytes.IndexByte(v, '\'')
		if i < 0 {
			break
		}
		_, _ = w.Write(v[:i+1])
		_ = w.WriteByte('\'')
		v = v[i+1:]
	}
	_, _ = w.Write(v)
	_ = w.WriteByte('\'')
}
