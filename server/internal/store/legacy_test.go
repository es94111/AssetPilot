package store_test

import (
	"go/ast"
	"go/parser"
	"go/token"
	"path/filepath"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgtype"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 正式站的資料庫是從 SQLite 時代一路升級上來的，和全新安裝的結構不同，也要能啟動。
func TestVerifySchemaAcceptsLegacyDatabase(t *testing.T) {
	t.Parallel()
	s := testdb.NewLegacy(t, 5)
	if _, err := s.VerifySchema(t.Context()); err != nil {
		t.Error(err)
	}
}

// 每一條查詢在兩種結構上都要能執行，參數與結果也要是同一種 Go 型別放得下的。
// 只檢查得到語法與型別，結果是否相同由 TEST_SCHEMA=legacy 的雙站比對確認。
func TestQueriesFitLegacySchema(t *testing.T) {
	t.Parallel()
	fresh, old := testdb.NewFresh(t), testdb.NewLegacy(t, 5)
	queries := generatedQueries(t)
	if len(queries) < 500 {
		t.Fatalf("只找到 %d 條查詢", len(queries))
	}
	for name, sql := range queries {
		want, err := describe(t, fresh, sql)
		if err != nil {
			t.Errorf("%s 在全新的結構：%v", name, err)
			continue
		}
		got, err := describe(t, old, sql)
		if err != nil {
			t.Errorf("%s 在舊結構：%v", name, err)
			continue
		}
		// ON CONFLICT 需要的不重複索引，規劃時才會檢查。
		if strings.Contains(sql, "ON CONFLICT") {
			if err := plan(t, old, sql); err != nil {
				t.Errorf("%s 在舊結構：%v", name, err)
			}
		}
		for i, oid := range want.ParamOIDs {
			if !sameGoType(oid, got.ParamOIDs[i]) {
				t.Errorf("%s 的參數 $%d：全新的結構是 %s，舊結構是 %s", name, i+1, typeName(oid), typeName(got.ParamOIDs[i]))
			}
		}
		for i, f := range want.Fields {
			if !sameGoType(f.DataTypeOID, got.Fields[i].DataTypeOID) {
				t.Errorf("%s 的結果 %s：全新的結構是 %s，舊結構是 %s", name, f.Name, typeName(f.DataTypeOID), typeName(got.Fields[i].DataTypeOID))
			}
		}
	}
}

var insertInto = regexp.MustCompile(`(?i)INSERT INTO (?:public\.)?(\w+)(?: AS \w+)?\s*\(([^)]*)\)`)

// 新增資料時沒有寫入的欄位會用預設值，兩種結構的預設值不同時，結果就不一樣。
func TestInsertsDoNotDependOnDefaults(t *testing.T) {
	t.Parallel()
	defaults := func(s *store.Store) map[string]string {
		rows, err := s.Pool.Query(t.Context(), `SELECT table_name || '.' || column_name, COALESCE(column_default, CASE is_nullable WHEN 'NO' THEN '一定要寫入' ELSE 'NULL' END)
			FROM information_schema.columns WHERE table_schema = 'public'`)
		if err != nil {
			t.Fatal(err)
		}
		out := map[string]string{}
		var name, value string
		if _, err := pgx.ForEachRow(rows, []any{&name, &value}, func() error { out[name] = value; return nil }); err != nil {
			t.Fatal(err)
		}
		return out
	}
	fresh, old := defaults(testdb.NewFresh(t)), defaults(testdb.NewLegacy(t, 5))
	// 這兩欄的預設值不同，但讀取時當成一樣，而且兩種結構都和 Node 寫入的相同。
	harmless := []string{"stock_recurring.next_date", "user_settings.pinned_currencies"}
	checked := 0
	for query, sql := range generatedQueries(t) {
		for _, m := range insertInto.FindAllStringSubmatch(sql, -1) {
			checked++
			written := map[string]bool{}
			for name := range strings.SplitSeq(m[2], ",") {
				written[strings.Trim(strings.TrimSpace(name), `"`)] = true
			}
			for column, value := range old {
				if name, ok := strings.CutPrefix(column, m[1]+"."); ok && !written[name] && fresh[column] != "" && fresh[column] != value && !slices.Contains(harmless, column) {
					t.Errorf("%s 沒有寫入 %s：全新的結構是 %s，舊結構是 %s", query, column, fresh[column], value)
				}
			}
		}
	}
	if checked < 70 {
		t.Errorf("只檢查了 %d 條", checked)
	}
}

func describe(t *testing.T, s *store.Store, sql string) (*pgconn.StatementDescription, error) {
	t.Helper()
	conn, err := s.Pool.Acquire(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	defer conn.Release()
	return conn.Conn().PgConn().Prepare(t.Context(), "", sql, nil)
}

// plan 只規劃，不執行。
func plan(t *testing.T, s *store.Store, sql string) error {
	t.Helper()
	conn, err := s.Pool.Acquire(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	defer conn.Release()
	_, err = conn.Conn().PgConn().Exec(t.Context(), "EXPLAIN (GENERIC_PLAN) "+sql).ReadAll()
	return err
}

// sameGoType 回報兩種欄位型別能不能共用同一個 Go 型別。整數搬家後變成 double precision，
// 值仍然是整數，pgx 可以直接和 int64 互換。
func sameGoType(want, got uint32) bool {
	integers := []uint32{pgtype.Int8OID, pgtype.Int4OID, pgtype.Float8OID}
	arrays := []uint32{pgtype.Int8ArrayOID, pgtype.Float8ArrayOID}
	return want == got || slices.Contains(integers, want) && slices.Contains(integers, got) ||
		slices.Contains(arrays, want) && slices.Contains(arrays, got)
}

func typeName(oid uint32) string {
	if t, ok := pgtype.NewMap().TypeForOID(oid); ok {
		return t.Name
	}
	return strconv.FormatUint(uint64(oid), 10)
}

// generatedQueries 讀出 sqlc 產生的每一條查詢，名稱 → SQL。
func generatedQueries(t *testing.T) map[string]string {
	t.Helper()
	files, err := filepath.Glob("../dbq/*.sql.go")
	if err != nil {
		t.Fatal(err)
	}
	queries := map[string]string{}
	for _, file := range files {
		f, err := parser.ParseFile(token.NewFileSet(), file, nil, 0)
		if err != nil {
			t.Fatal(err)
		}
		for _, d := range f.Decls {
			g, ok := d.(*ast.GenDecl)
			if !ok || g.Tok != token.CONST {
				continue
			}
			for _, spec := range g.Specs {
				v := spec.(*ast.ValueSpec)
				if lit, ok := v.Values[0].(*ast.BasicLit); ok && lit.Kind == token.STRING {
					if text, err := strconv.Unquote(lit.Value); err == nil && strings.HasPrefix(text, "-- name: ") {
						queries[v.Names[0].Name] = text
					}
				}
			}
		}
	}
	return queries
}

// 沒有比對到的功能也要能用：舊結構的整數欄位是 double precision，這裡確認 pgx 讀寫都不會失真。
func TestIntegersInDoublePrecision(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	const ms = int64(1<<53 - 1)
	var one, back int64
	var pointer, null *int64
	var many []int64
	err := s.Pool.QueryRow(t.Context(), `SELECT $1::float8, $2::float8, $3::float8, NULL::float8, $4::float8[]`, 1, ms, new(ms), []int64{1, ms}).
		Scan(&one, &back, &pointer, &null, &many)
	if err != nil || one != 1 || back != ms || pointer == nil || *pointer != ms || null != nil || !slices.Equal(many, []int64{1, ms}) {
		t.Errorf("得到 %v %v %v %v %v %v", one, back, pointer, null, many, err)
	}
}
