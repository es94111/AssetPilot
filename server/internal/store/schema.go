package store

import (
	"cmp"
	"context"
	"crypto/sha256"
	_ "embed"
	"encoding/hex"
	"fmt"
	"maps"
	"slices"
	"strings"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/db"
)

//go:embed catalog.sql
var catalogSQL string

// SchemaObject 是資料庫裡的一個物件，名稱含所屬的資料表。
type SchemaObject struct {
	Kind, Name, Definition string
}

type beginner interface {
	BeginTx(ctx context.Context, opts pgx.TxOptions) (pgx.Tx, error)
}

// SchemaObjects 用唯讀交易讀出 public 的資料表、欄位、索引、限制、觸發器與函式。
func SchemaObjects(ctx context.Context, conn beginner) (objects []SchemaObject, err error) {
	err = pgx.BeginTxFunc(ctx, conn, pgx.TxOptions{IsoLevel: pgx.RepeatableRead, AccessMode: pgx.ReadOnly}, func(tx pgx.Tx) error {
		if _, err := tx.Exec(ctx, "SELECT set_config('search_path', '', true)"); err != nil {
			return err
		}
		rows, err := tx.Query(ctx, catalogSQL)
		if err != nil {
			return err
		}
		objects, err = pgx.CollectRows(rows, pgx.RowToStructByPos[SchemaObject])
		return err
	})
	// 不用資料庫的排序，結果才不受定序影響。
	slices.SortFunc(objects, func(a, b SchemaObject) int {
		return cmp.Or(cmp.Compare(a.Kind, b.Kind), cmp.Compare(a.Name, b.Name))
	})
	return objects, err
}

// SchemaFingerprint 產生 db/schema.fingerprint 的內容。
func SchemaFingerprint(objects []SchemaObject) string {
	var b strings.Builder
	for _, o := range objects {
		fmt.Fprintf(&b, "%s\t%s\t%s\n", o.Kind, o.Name, digest(o.Definition))
	}
	return b.String()
}

func digest(definition string) string {
	sum := sha256.Sum256([]byte(definition))
	return hex.EncodeToString(sum[:8])
}

// SchemaError 列出和 db/schema.sql 不同的物件。
type SchemaError struct {
	Missing, Different, Unexpected []string
}

func (e *SchemaError) Error() string {
	var parts []string
	if len(e.Missing) > 0 {
		parts = append(parts, "缺少"+strings.Join(e.Missing, "、"))
	}
	if len(e.Different) > 0 {
		parts = append(parts, "定義不同的有"+strings.Join(e.Different, "、"))
	}
	if len(e.Unexpected) > 0 {
		parts = append(parts, "多出"+strings.Join(e.Unexpected, "、"))
	}
	return "資料庫結構與程式不符：" + strings.Join(parts, "；")
}

var kindNames = map[string]string{
	"table": "資料表", "column": "欄位", "index": "索引", "constraint": "限制", "trigger": "觸發器", "function": "函式", "type": "型別",
}

// VerifySchema 確認資料庫有程式需要的所有結構，只讀不改。不符時回傳 *SchemaError。
//
// 有兩種差異不算錯誤：db/schema.upgraded 列出的舊版升級差異，以及已停用功能留下的
// 資料表、欄位、索引與函式。多出的限制和觸發器會改變寫入結果，所以要回報。
func (s *Store) VerifySchema(ctx context.Context) error {
	objects, err := SchemaObjects(ctx, s.Pool)
	if err != nil {
		return fmt.Errorf("讀取資料庫結構: %w", err)
	}
	expected, upgraded := schemaLines(db.Fingerprint), schemaLines(db.Upgraded)
	actual := schemaLines(SchemaFingerprint(objects))
	e := &SchemaError{}
	for _, o := range slices.SortedFunc(maps.Keys(expected), schemaKey.compare) {
		if table := o.table(); table.name != "" && actual[table] == "" {
			continue // 整張表都沒有，不必再列出它的每個欄位
		}
		got, old := actual[o], upgraded[o]
		switch {
		case got == expected[o], got == "" && old == "-", got != "" && got == digest(old):
		case got == "":
			e.Missing = append(e.Missing, o.String())
		default:
			e.Different = append(e.Different, o.String())
		}
	}
	for _, o := range slices.SortedFunc(maps.Keys(actual), schemaKey.compare) {
		if (o.kind == "constraint" || o.kind == "trigger") && expected[o] == "" && expected[o.table()] != "" {
			e.Unexpected = append(e.Unexpected, o.String())
		}
	}
	if len(e.Missing)+len(e.Different)+len(e.Unexpected) > 0 {
		return e
	}
	return nil
}

type schemaKey struct{ kind, name string }

func (k schemaKey) String() string { return kindNames[k.kind] + " " + k.name }

func (k schemaKey) compare(other schemaKey) int {
	return cmp.Or(cmp.Compare(k.kind, other.kind), cmp.Compare(k.name, other.name))
}

// table 回傳欄位、限制或觸發器所屬的資料表。其他種類沒有所屬的表，名稱是空的。
func (k schemaKey) table() schemaKey {
	if k.kind != "column" && k.kind != "constraint" && k.kind != "trigger" {
		return schemaKey{}
	}
	name, _, _ := strings.Cut(k.name, ".")
	return schemaKey{"table", name}
}

// schemaLines 讀取「種類、名稱、內容」三欄的文字，略過註解。
func schemaLines(text string) map[schemaKey]string {
	m := map[schemaKey]string{}
	for line := range strings.Lines(text) {
		if fields := strings.SplitN(strings.TrimSuffix(line, "\n"), "\t", 3); len(fields) == 3 && !strings.HasPrefix(line, "#") {
			m[schemaKey{fields[0], fields[1]}] = fields[2]
		}
	}
	return m
}
