package backup

import (
	"errors"
	"io"
	"maps"
	"slices"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 欄位名稱和型別、函式或關鍵字相同時，允許清單仍然有效。
//
// PostgreSQL 會擋下子查詢和 (函式)(參數)，但是 regclass 'public.users' 和 xml '…' 還原得進去，
// 之後匯出會被自己的規則拒絕，網站從此不能備份，也不能再還原。
func TestColumnNamesDoNotBypassRules(t *testing.T) {
	t.Parallel()
	for _, c := range []struct{ column, check string }{
		{"regclass", `regclass 'public.users' IS NOT NULL`}, {"regclass", `"regclass" 'public.users' IS NOT NULL`},
		{"regclass", `(regclass) 'public.users' IS NOT NULL`}, {"xml", `xml '<a/>' IS NOT NULL`}, {"xml", `XML '<a/>' IS NOT NULL`},
		{"select", `(select true)`}, {"current_user", `current_user <> 'x'`}, {"user", `user <> 'x'`}, {"session_user", `lower(session_user) <> 'x'`},
		{"pg_read_file", `(pg_read_file)('PG_VERSION') IS NOT NULL`}, {"pg_read_file", `"pg_read_file"('PG_VERSION') IS NOT NULL`},
		{"pg_sleep", `"note" = ANY (ARRAY[pg_sleep](1))`}, {"note2", `note2 'x' IS NOT NULL`},
	} {
		table := `CREATE TABLE "carrier" ("note" text, "` + c.column + `" text);`
		for _, statement := range []string{
			`ALTER TABLE "carrier" ADD CONSTRAINT "c" CHECK (` + c.check + `);`,
			`CREATE INDEX "i" ON "carrier" USING btree ((` + c.check + `));`,
			`CREATE INDEX "i" ON "carrier" USING btree ("note") WHERE (` + c.check + `);`,
		} {
			_, err := inspect(SQLText(backupOf(table, statement)))
			if _, invalid := errors.AsType[*ValidationError](err); !invalid {
				t.Errorf("沒有拒絕 %s（%v）", statement, err)
			}
		}
	}
	for _, column := range []string{"current_user", "select", "session_user"} { // 索引的欄位可以不加括號直接寫
		_, err := inspect(SQLText(backupOf(`CREATE TABLE "carrier" ("`+column+`" text);`, `CREATE INDEX "i" ON "carrier" USING btree (`+column+`);`)))
		if _, invalid := errors.AsType[*ValidationError](err); !invalid {
			t.Errorf("沒有拒絕索引裡的 %s（%v）", column, err)
		}
	}
}

// 清單要包含這個版本的 PostgreSQL 全部的關鍵字。
func TestKeywordsMatchPostgres(t *testing.T) {
	t.Parallel()
	list := testdb.One[string](t, testdb.New(t), "SELECT string_agg(word, ' ') FROM pg_get_keywords() WHERE catcode <> 'U'")
	for word := range words(list) {
		if !keywords[word] {
			t.Errorf("缺少關鍵字 %s", word)
		}
	}
}

// 欄位名稱和關鍵字、型別或函式相同時，PostgreSQL 印出來的定義仍然要能備份與還原。
// 允許清單裡的每一個型別也都要能來回一次：還原得進去卻匯不出來，網站就不能再備份。
func TestAllowedNamesRoundTrip(t *testing.T) {
	t.Parallel()
	db := testdb.New(t)
	var columns []string
	for _, name := range slices.Sorted(maps.Keys(safeTypes)) {
		columns = append(columns, `"t_`+name+`" `+name, `"a_`+name+`" `+name+`[]`)
	}
	testdb.Exec(t, db, "CREATE TABLE zz_types ("+strings.Join(columns, ", ")+`, one "char", bits bit(3), more bit varying(5), at time(3), zoned timestamp(3) with time zone, codes varchar(4)[], prices numeric(8,2)[])`)
	testdb.Exec(t, db, "INSERT INTO zz_types (one, bits, more, at, zoned, t_money, t_point, t_bpchar) VALUES ('x', '101', '11', '01:02:03.004', now(), '-1234.5', '(0.1,2)', 'long')")
	for _, name := range slices.Sorted(maps.Keys(keywords)) {
		column := ident(name)
		testdb.Exec(t, db, "CREATE TABLE "+ident("zz_"+name)+" ("+column+" text DEFAULT 'a', CHECK (lower("+column+") <> 'x' AND ("+column+" IS NOT NULL OR "+column+" LIKE 'y%')), UNIQUE ("+column+"))")
		testdb.Exec(t, db, "CREATE INDEX ON "+ident("zz_"+name)+" ("+column+" text_pattern_ops, upper("+column+")) WHERE "+column+" > 'b'")
	}
	s := newService(t, db, nil)
	before, shape, sql := contents(t, db), structure(t, db), exported(t, s)
	if err := s.RestoreSQL(t.Context(), SQLText(sql), RestoreOptions{}); err != nil {
		t.Fatal(err)
	}
	diff(t, "還原後", contents(t, db), before)
	if structure(t, db) != shape {
		t.Error("還原後結構不同")
	}
	again := strings.Split(exported(t, s), "\n")
	for i, line := range strings.Split(sql, "\n") {
		if i >= len(again) || again[i] != line {
			t.Fatalf("還原後再匯出，第 %d 行不同，原本是 %s", i+1, line)
		}
	}

	// 指定型別的寫法也一樣，還原後要能再匯出。
	var checks []string
	for i, name := range slices.Sorted(maps.Keys(safeTypes)) {
		if name != "json" && name != "point" { // 這兩種不能比較
			checks = append(checks, `ALTER TABLE "typed" ADD CONSTRAINT "c`+string(rune('a'+i%26))+name+`" CHECK (`+name+` '`+sample(name)+`' IS NOT NULL OR '`+sample(name)+`'::"`+name+`" IS NULL);`)
		}
	}
	quotable := func(statement string) bool { // bigint 這類是 SQL 的寫法，加上引號就找不到
		for _, name := range []string{"bigint", "integer", "smallint", "decimal", "real", "boolean"} {
			if strings.Contains(statement, `"`+name+`"`) {
				return false
			}
		}
		return true
	}
	typed := backupOf(append([]string{`CREATE TABLE "typed" ("note" text);`}, slices.DeleteFunc(checks, func(c string) bool { return !quotable(c) })...)...)
	other := testdb.New(t)
	s = newService(t, other, nil)
	if err := s.RestoreSQL(t.Context(), SQLText(typed), RestoreOptions{}); err != nil {
		t.Fatal(err)
	}
	if _, err := s.CreateSQL(t.Context(), io.Discard, SQLOptions{LimitSize: true}); err != nil {
		t.Error("還原後不能再備份：", err)
	}
}

// sample 是各種型別都收的內容。
func sample(name string) string {
	switch {
	case strings.HasSuffix(name, "range"):
		return "empty"
	case strings.HasPrefix(name, "bool"):
		return "t"
	case strings.HasPrefix(name, "date"), strings.HasPrefix(name, "timestamp"):
		return "2026-01-02"
	}
	if known, ok := map[string]string{
		"uuid": "00000000-0000-0000-0000-000000000000", "timetz": "01:02:03+00", "interval": "1 day", "macaddr": "00:00:00:00:00:00", "inet": "::1", "cidr": "::1",
	}[name]; ok {
		return known
	}
	return "1"
}

// quote_all_identifiers 開啟時，v6.19.0 匯出的型別、函式、欄位與索引種類都有引號。這種檔案也要還原得回來。
func TestRestoreQuotedIdentifiers(t *testing.T) {
	t.Parallel()
	db := testdb.New(t)
	everyType(t, db)
	fill(t, db, goBigint)
	before, shape := contents(t, db), structure(t, db)
	var text strings.Builder
	if err := db.ReadSnapshot(t.Context(), func(tx pgx.Tx) error {
		if err := pin(t.Context(), tx); err != nil {
			return err
		}
		if _, err := tx.Exec(t.Context(), "SET LOCAL quote_all_identifiers = on"); err != nil {
			return err
		}
		tables, err := backupTables(t.Context(), tx)
		if err != nil {
			return err
		}
		return writeDump(t.Context(), tx, &text, tables, fixedNow, nil)
	}); err != nil {
		t.Fatal(err)
	}
	for _, quoted := range []string{`USING "btree" ("lower"("select") COLLATE "C" "text_pattern_ops" DESC)`, `"user_id" "text"`, `'::"text"`} {
		if !strings.Contains(text.String(), quoted) {
			t.Errorf("檔案裡沒有 %s", quoted)
		}
	}
	if err := newService(t, db, nil).RestoreSQL(t.Context(), SQLText(text.String()), RestoreOptions{}); err != nil {
		t.Fatal(err)
	}
	diff(t, "還原後", contents(t, db), forgotten(before))
	if structure(t, db) != shape {
		t.Error("還原後結構不同")
	}
}
