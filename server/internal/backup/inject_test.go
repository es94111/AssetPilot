package backup

import (
	"errors"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/db"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func backupOf(statements ...string) string {
	return backupHeader + "\nBEGIN;\n" + strings.Join(statements, "\n") + "\nCOMMIT;\n"
}

const carrier = `CREATE TABLE "carrier" ("note" text);`

// 夾帶指令的備份在檢查時就要拒絕，不會連到資料庫。
func TestBackupCannotCarryCommands(t *testing.T) {
	t.Parallel()
	value := func(v string) string { return carrier + "\n" + `INSERT INTO "carrier" ("note") VALUES (` + v + `);` }
	add := func(definition string) string {
		return carrier + "\n" + `ALTER TABLE "carrier" ADD CONSTRAINT "c" ` + definition + ";"
	}
	index := func(rest string) string {
		return carrier + "\nCREATE INDEX i ON public.carrier USING btree " + rest + ";"
	}
	for name, sql := range map[string]string{
		// E'\'' 對 PostgreSQL 是一個引號，只數引號的話會以為字串還沒結束，後面整段都被當成資料。
		"E 字串":     value(`E'\'');CREATE FUNCTION x() RETURNS int LANGUAGE sql AS 'SELECT 48';--'`),
		"E 字串夾帶提交": value(`E'\'');DROP TABLE users;COMMIT;SELECT 1/0;--'`),
		"E 和字串分開":  value(`E '\'');SELECT 1;--'`),
		"B 字串":     value(`B'1'`),
		"X 字串":     value(`x'1F'`),
		"N 字串":     value(`N'a'`),
		"U& 字串":    value(`U&'\0061'`),
		"錢字號":      value(`$$a$$`),
		"連續字串":     value("'a'\n'b'"),
		"轉型":       value(`'a'::text`),
		"有型別的常數":   value(`date '2026-01-01'`),
		"函式":       value(`pg_read_file('PG_VERSION')`),
		"沒有括號的函式":  value(`current_user`),
		"子查詢":      value(`(SELECT string_agg(usename, ',') FROM pg_user)`),
		"運算":       value(`1+1`),
		"預設值":      value(`DEFAULT`),
		"兩列":       value(`1), (2`),
		"資料列後面接其他": strings.TrimSuffix(value(`1`), ";") + ` RETURNING pg_sleep(1);`,
		"欄位數不符":    value(`1, 2`),
		"數字接文字":    value(`1a`),
		"奇怪的數字":    value(`1.2.3`),

		"建表時查詢":         `CREATE TABLE "carrier" ("note") AS (SELECT version());`,
		"建表後查詢":         `CREATE TABLE "carrier" ("note" text) AS (SELECT version());`,
		"繼承":            `CREATE TABLE "carrier" ("note" text) INHERITS (users);`,
		"分割":            `CREATE TABLE "carrier" PARTITION OF users DEFAULT;`,
		"複製結構":          `CREATE TABLE "carrier" (LIKE users);`,
		"儲存參數":          `CREATE TABLE "carrier" ("note" text) TABLESPACE x;`,
		"計算欄位":          `CREATE TABLE "carrier" ("note" text, "b" text GENERATED ALWAYS AS (pg_read_file('x')) STORED);`,
		"預設值的函式":        `CREATE TABLE "carrier" ("note" text DEFAULT pg_read_file('PG_VERSION'));`,
		"預設值的查詢":        `CREATE TABLE "carrier" ("note" text DEFAULT (SELECT 1));`,
		"自訂型別":          `CREATE TABLE "carrier" ("note" evil);`,
		"其他 schema 的型別": `CREATE TABLE "carrier" ("note" evil.text);`,
		"限定 schema 的函式": `CREATE TABLE "carrier" ("note" text DEFAULT evil.now());`,
		"有引號的函式":        `CREATE TABLE "carrier" ("note" text DEFAULT "pg_read_file"('x'));`,
		"欄位的檢查條件":       `CREATE TABLE "carrier" ("note" text CHECK (pg_sleep(1) IS NULL));`,

		"跳脫的函式名稱":     add(`CHECK (U&"pg\005fread\005ffile"("note") IS NOT NULL)`),
		"約束的函式":       add(`CHECK (query_to_xml('select 1', true, false, '') IS NOT NULL)`),
		"約束的查詢":       add(`CHECK ((SELECT true))`),
		"約束提早結束":      add(`CHECK (true)) , ALTER COLUMN "note" TYPE text USING (version()`),
		"第二個動作":       add(`CHECK (true), ALTER COLUMN "note" TYPE text USING version()`),
		"別的資料表的欄位":    add(`CHECK (password_hash = 'x'::text)`),
		"指定運算子":       add(`CHECK (note OPERATOR(evil.=) 'x'::text)`),
		"用索引當限制":      add(`UNIQUE USING INDEX x`),
		"排除限制":        add(`EXCLUDE USING gist (note WITH =)`),
		"外部鍵的 schema": add(`FOREIGN KEY (note) REFERENCES evil.users(id)`),
		"索引的函式":       index(`(pg_read_file(note))`),
		"索引條件的函式":     index(`(note) WHERE (pg_sleep(1) IS NULL)`),
		"索引的表格空間":     index(`(note) TABLESPACE x`),
		"沒有這張表的索引":    `CREATE INDEX i ON public.users USING btree (id);`,

		"其他 ALTER":  `ALTER TABLE "users" DISABLE TRIGGER ALL;`,
		"改擁有者":      `ALTER TABLE "users" OWNER TO x;`,
		"刪除多張表":     `DROP TABLE IF EXISTS "a" CASCADE, "b";`,
		"註解用 CR 結束": carrier + "\n-- 註解\rDROP TABLE users;",
		"COPY":      `COPY "users" FROM PROGRAM 'id';`,
		"DO":        `DO 'BEGIN END';`,
		"SET":       `SET standard_conforming_strings = off;`,
	} {
		_, err := inspect(SQLText(backupOf(sql)))
		var invalid *ValidationError
		if !errors.As(err, &invalid) {
			t.Errorf("%s：沒有被拒絕（%v）\n%s", name, err, sql)
		}
	}
}

// AssetPilot 現在與舊版的全部結構都要在允許清單內。
func TestOwnSchemaIsAllowed(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	check := func(what string) {
		t.Helper()
		sql := dumpText(t, newService(t, s, nil), SQLOptions{LimitSize: true})
		created, err := inspect(SQLText(sql))
		if err != nil || len(created) != tableCount() {
			t.Errorf("%s：建立 %d 張表，%v", what, len(created), err)
		}
	}
	check("全新的資料庫")
	fill(t, s, goBigint)
	ageSchema(t, s)
	check("從舊版升級的資料庫")
	if db.Upgraded == "" {
		t.Error("沒有讀到 schema.upgraded")
	}
}

// 資料庫把 standard_conforming_strings 設成 off 時，反斜線會跳脫引號，檢查看到的和執行的就不同。
func TestRestoreFixesStringRules(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	if !testdb.StringRules(t, s) {
		t.Skip("PostgreSQL 19 起不能關閉 standard_conforming_strings，沒有這個風險")
	}
	prepareNote(t, s)
	testdb.Exec(t, s, "ALTER DATABASE "+ident(testdb.One[string](t, s, "SELECT current_database()"))+" SET standard_conforming_strings = off")
	s.Pool.Reset()
	if got := testdb.One[string](t, s, "SHOW standard_conforming_strings"); got != "off" {
		t.Fatal("設定沒有生效：", got)
	}
	service := newService(t, s, nil)
	// 檢查時是兩個字串 \ 和 );DROP …，設成 off 時第一個字串會吃掉後面的引號。
	sql := backupOf(`CREATE TABLE "carrier" ("a" text, "b" text);`, `INSERT INTO "carrier" ("a", "b") VALUES ('\', ');DROP TABLE fixture;--');`)
	if err := service.RestoreSQL(t.Context(), SQLText(sql), RestoreOptions{}); err != nil {
		t.Fatal(err)
	}
	if got := testdb.One[string](t, s, "SELECT a || '|' || b FROM carrier"); got != `\|);DROP TABLE fixture;--` {
		t.Errorf("還原的內容是 %q", got)
	}
	testdb.One[int](t, s, "SELECT count(*) FROM fixture")
}

// 第二道防線：就算檢查放行了，伺服器也不接受一次兩句。
func TestOneStatementAtATime(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	prepareNote(t, s)
	err := s.InTx(t.Context(), func(tx pgx.Tx) error {
		b := &statementBatch{tx: tx}
		return errors.Join(b.add(t.Context(), []byte("SELECT 1; DROP TABLE fixture; COMMIT")), b.flush(t.Context()))
	})
	if err == nil || !strings.Contains(err.Error(), "multiple commands") {
		t.Errorf("得到 %v", err)
	}
	testdb.One[int](t, s, "SELECT count(*) FROM fixture")
}
