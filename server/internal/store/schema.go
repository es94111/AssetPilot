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
		objects, err = readObjects(ctx, tx)
		return err
	})
	return objects, err
}

// readObjects 會改變 tx 的 search_path 與 quote_all_identifiers，直到 tx 結束。
// 比對的是 PostgreSQL 印出來的定義，部署者替資料庫設定的參數會改變印出來的樣子。
func readObjects(ctx context.Context, tx pgx.Tx) ([]SchemaObject, error) {
	if _, err := tx.Exec(ctx, "SELECT set_config('search_path', '', true), set_config('quote_all_identifiers', 'off', true)"); err != nil {
		return nil, err
	}
	rows, err := tx.Query(ctx, catalogSQL)
	if err != nil {
		return nil, err
	}
	objects, err := pgx.CollectRows(rows, pgx.RowToStructByPos[SchemaObject])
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
	Missing, Different []string
}

func (e *SchemaError) Error() string {
	var parts []string
	if len(e.Missing) > 0 {
		parts = append(parts, "缺少"+strings.Join(e.Missing, "、"))
	}
	if len(e.Different) > 0 {
		parts = append(parts, "定義不同的有"+strings.Join(e.Different, "、"))
	}
	return "資料庫結構與程式不符：" + strings.Join(parts, "；")
}

var kindNames = map[string]string{
	"table": "資料表", "column": "欄位", "index": "索引", "constraint": "限制", "trigger": "觸發器", "function": "函式", "type": "型別",
}

// VerifySchema 確認資料庫有程式需要的所有結構，只讀不改。缺少或定義不同時回傳 *SchemaError。
//
// 多出來的東西不擋啟動，部署者可能自己加過，Node 版也照常運作。其中限制和觸發器
// 會影響寫入結果，所以用 extra 回傳名稱，讓呼叫端寫進紀錄。
// db/schema.upgraded 與 db/schema.legacy 列出的舊版差異也不算錯誤。
func (s *Store) VerifySchema(ctx context.Context) (extra []string, err error) {
	objects, err := SchemaObjects(ctx, s.Pool)
	if err != nil {
		return nil, fmt.Errorf("讀取資料庫結構: %w", err)
	}
	return checkSchema(objects)
}

// VerifySchemaIn 和 VerifySchema 相同，但檢查的是 tx 裡還沒提交的樣子。tx 之後可以繼續使用。
func VerifySchemaIn(ctx context.Context, tx pgx.Tx) error {
	inner, err := tx.Begin(ctx)
	if err != nil {
		return err
	}
	objects, err := readObjects(ctx, inner)
	if undo := inner.Rollback(ctx); err == nil { // 還原 search_path
		err = undo
	}
	if err != nil {
		return fmt.Errorf("讀取資料庫結構: %w", err)
	}
	_, err = checkSchema(objects)
	return err
}

func checkSchema(objects []SchemaObject) (extra []string, err error) {
	expected, upgraded := schemaLines(db.Fingerprint), upgradedLines()
	actual := schemaLines(SchemaFingerprint(objects))
	e := &SchemaError{}
	for _, o := range slices.SortedFunc(maps.Keys(expected), schemaKey.compare) {
		if table := o.table(); table.name != "" && actual[table] == "" {
			continue // 整張表都沒有，不必再列出它的每個欄位
		}
		got := actual[o]
		known := func(old string) bool { return got == "" && old == "-" || got != "" && got == digest(old) }
		switch {
		case got == expected[o], slices.ContainsFunc(upgraded[o], known):
		case got == "":
			e.Missing = append(e.Missing, o.String())
		default:
			e.Different = append(e.Different, o.String())
		}
	}
	for _, o := range slices.SortedFunc(maps.Keys(actual), schemaKey.compare) {
		if (o.kind == "constraint" || o.kind == "trigger") && expected[o] == "" && expected[o.table()] != "" {
			extra = append(extra, o.String())
		}
	}
	if len(e.Missing)+len(e.Different) > 0 {
		return extra, e
	}
	return extra, nil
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
	eachSchemaLine(text, func(k schemaKey, content string) { m[k] = content })
	return m
}

// upgradedLines 是舊資料庫裡可以接受的定義。同一項可能有好幾種，不同時期開始使用的資料庫不一樣。
func upgradedLines() map[schemaKey][]string {
	m := map[schemaKey][]string{}
	eachSchemaLine(db.Upgraded+db.Legacy, func(k schemaKey, content string) { m[k] = append(m[k], content) })
	return m
}

func eachSchemaLine(text string, fn func(k schemaKey, content string)) {
	for line := range strings.Lines(text) {
		if fields := strings.SplitN(strings.TrimSuffix(line, "\n"), "\t", 3); len(fields) == 3 && !strings.HasPrefix(line, "#") {
			fn(schemaKey{fields[0], fields[1]}, fields[2])
		}
	}
}
