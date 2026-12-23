package backup

import (
	"errors"
	"fmt"
	"os"
	"os/exec"
	"runtime/debug"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5/pgconn"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func nested(open, inner, shut string, depth int) string {
	return backupOf(carrier, `ALTER TABLE "carrier" ADD CONSTRAINT "c" CHECK (`+strings.Repeat(open, depth)+inner+strings.Repeat(shut, depth)+");")
}

// Go 的堆疊用完時整個程式會直接結束，recover 也攔不住。這裡把上限調低，在另一個程序裡餵很深的內容。
func TestDeepNestingIsRejected(t *testing.T) {
	if os.Getenv("NESTING_CHILD") != "" {
		debug.SetMaxStack(1 << 20)
		for name, sql := range map[string]string{
			"extract": nested("extract(a from ", "note", ")", 400_000), "括號": nested("(", "note", ")", 400_000), "陣列": nested("array[", "note", "]", 400_000),
			"函式":   nested("lower(", "note", ")", 400_000),
			"索引":   backupOf(carrier, "CREATE INDEX i ON public.carrier USING btree ("+strings.Repeat("(", 400_000)+"note"+strings.Repeat(")", 400_000)+");"),
			"預設值":  backupOf(`CREATE TABLE "x" ("a" text DEFAULT ` + strings.Repeat("coalesce(", 400_000) + "'a'" + strings.Repeat(")", 400_000) + ");"),
			"型別陣列": backupOf(`CREATE TABLE "x" ("a" text` + strings.Repeat("[]", 400_000) + ");"),
		} {
			if _, err := inspect(SQLText(sql)); !errors.Is(err, errUnexpected) {
				t.Errorf("%s：得到 %v", name, err)
			}
		}
		return
	}
	cmd := exec.CommandContext(t.Context(), os.Args[0], "-test.run=^TestDeepNestingIsRejected$")
	cmd.Env = append(os.Environ(), "NESTING_CHILD=1")
	if out, err := cmd.CombinedOutput(); err != nil {
		t.Errorf("%v：%.500s", err, out)
	}
	for depth, accepted := range map[int]bool{maxDepth - 1: true, maxDepth + 1: false} {
		for _, open := range []string{"(", "extract(a from ", "lower("} {
			if _, err := inspect(SQLText(nested(open, "note", ")", depth))); (err == nil) != accepted {
				t.Errorf("%s 的 %d 層：%v", open, depth, err)
			}
		}
	}
}

// 沒有括號的長串由 PostgreSQL 自己擋下，資料庫不能因此中斷。
func TestLongChainsFailCleanly(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	prepareNote(t, s)
	service := newService(t, s, nil)
	for name, inner := range map[string]string{
		"轉型": "note" + strings.Repeat("::text", 150_000) + " IS NULL", "否定": strings.Repeat("NOT ", 200_000) + "true", "運算": "0 < 1" + strings.Repeat("+1", 400_000),
		"條件": "true" + strings.Repeat(" AND true", 100_000), "清單": "note IN ('a'" + strings.Repeat(", 'a'", 150_000) + ")",
	} {
		err := service.RestoreSQL(t.Context(), SQLText(backupOf(`DROP TABLE IF EXISTS "carrier" CASCADE;`, carrier, `ALTER TABLE "carrier" ADD CONSTRAINT "c" CHECK (`+inner+");")), RestoreOptions{})
		t.Logf("%s：%.100v", name, err)
		if _, down := errors.AsType[*pgconn.ConnectError](err); down || testdb.One[string](t, s, "SELECT note FROM fixture") != "original" {
			t.Errorf("%s：資料庫中斷或資料改變：%v", name, err)
		}
	}
}

func TestStructureLimits(t *testing.T) {
	t.Parallel()
	columns := func(table string, n int) string {
		var b strings.Builder
		for i := range n {
			fmt.Fprintf(&b, `, "c%d" text`, i)
		}
		return `CREATE TABLE "` + table + `" (` + b.String()[2:] + ");"
	}
	tables := func(n, width int) string {
		list := make([]string, n)
		for i := range list {
			list[i] = columns(fmt.Sprint("t", i), width)
		}
		return strings.Join(list, "\n")
	}
	indexes := func(n int) string {
		return carrier + "\n" + strings.Repeat("CREATE INDEX i ON public.carrier USING btree (note);\n", n)
	}
	check := func(expression string) string {
		return carrier + "\n" + `ALTER TABLE "carrier" ADD CONSTRAINT "c" CHECK (` + expression + ");"
	}
	names := func(n int) string { return strings.Repeat(`"a", `, n-1) + `"a"` }
	for name, c := range map[string]struct {
		sql      string
		accepted bool
	}{
		"1600 個欄位": {columns("t", maxColumns), true},
		"1601 個欄位": {columns("t", maxColumns+1), false},
		"太多寫入的欄位":  {carrier + "\n" + `INSERT INTO "carrier" (` + names(maxColumns+1) + `) VALUES (` + strings.Repeat("1, ", maxColumns) + `1);`, false},
		"5000 張表":  {tables(maxTables, 1), true},
		"5001 張表":  {tables(maxTables+1, 1), false},
		"欄位總數太多":   {tables(maxAllColumns/1000+1, 1000), false},
		"64 個索引":   {indexes(maxIndexes), true},
		"65 個索引":   {indexes(maxIndexes + 1), false},
		"接 16 次":   {check("note" + strings.Repeat(" || note", maxConcats) + " <> 'a'::text"), true},
		"接 17 次":   {check("note" + strings.Repeat(" || note", maxConcats+1) + " <> 'a'::text"), false},
		"取代":       {check("replace(note, 'a'::text, 'aaaa'::text) <> 'a'::text"), false},
		"重複":       {check("repeat(note, 1000) <> 'a'::text"), false},
		"次方":       {check("((10)::numeric ^ (1000)::numeric) > (0)::numeric"), false},
		"補滿的長度":    {`CREATE TABLE "x" ("a" character(1000), "b" bit(1000), "c" character varying(100000), "d" char(8)[]);`, true},
		"補太長":      {`CREATE TABLE "x" ("a" character(1001));`, false},
		"補太長的位元":   {`CREATE TABLE "x" ("a" bit(83886080));`, false},
		"轉型時補太長":   {check("note = 'a'::bpchar(10485760)"), false},
		"太長的定義":    {carrier + "\n" + `ALTER TABLE "carrier" ADD CONSTRAINT "c" CHECK (note <> '` + strings.Repeat("a", maxDefinition) + `'::text);`, false},
		"很長的資料":    {carrier + "\n" + `INSERT INTO "carrier" ("note") VALUES ('` + strings.Repeat("a", 3*maxDefinition) + `');`, true},
	} {
		if _, err := inspect(SQLText(backupOf(c.sql))); (err == nil) != c.accepted {
			t.Errorf("%s：%v", name, err)
		}
	}
}

// 刻意做得很大的一句要提早拒絕。只有很長的文字需要整句放進記憶體，擴充緩衝區時會有兩份。
func TestParserMemoryIsBounded(t *testing.T) {
	const size = 20 << 20
	for name, c := range map[string]struct {
		sql   string
		limit int
	}{
		"括號": {backupOf(carrier, `ALTER TABLE "carrier" ADD CONSTRAINT "c" CHECK (`+strings.Repeat("(", size)+");"), 10},
		"欄位": {backupOf(carrier, `INSERT INTO "carrier" ("a"`+strings.Repeat(`,"a"`, size/4)+`) VALUES (1);`), 10},
		"文字": {backupOf(carrier, `INSERT INTO "carrier" ("note") VALUES ('`+strings.Repeat("a", size)+`');`), 90},
		"數值": {backupOf(carrier, `INSERT INTO "carrier" ("a") VALUES (1`+strings.Repeat(`,1`, size/2)+`);`), 10},
	} {
		used := int(peak(func() {
			if _, err := inspect(SQLText(c.sql)); (err == nil) != (name == "文字") {
				t.Errorf("%s：得到 %v", name, err)
			}
		}) >> 20)
		t.Logf("%s：檔案 %d MB，記憶體最多增加 %d MB", name, len(c.sql)>>20, used)
		if used > c.limit {
			t.Errorf("%s：用了 %d MB，上限 %d MB", name, used, c.limit)
		}
	}
}
