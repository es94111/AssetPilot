package backup

import (
	"errors"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 備份只能碰到它自己建立的資料表。這裡逐一列出能指到外面的寫法，檢查時就要拒絕。
func TestBackupStaysInsideItsOwnTables(t *testing.T) {
	t.Parallel()
	add := func(definition string) string {
		return carrier + "\n" + `ALTER TABLE "carrier" ADD CONSTRAINT "c" ` + definition + ";"
	}
	index := func(rest string) string { return carrier + "\nCREATE INDEX i ON " + rest + ";" }
	cases := map[string]string{
		"寫入別的資料表":    carrier + "\n" + `INSERT INTO "users" ("id") VALUES ('x');`,
		"寫入時漏掉欄位":    `CREATE TABLE "x" ("a" text, "b" text DEFAULT 'x'::text);` + "\n" + `INSERT INTO "x" ("a") VALUES ('x');`,
		"先寫入才建立":     `INSERT INTO "carrier" ("note") VALUES ('x');` + "\n" + carrier,
		"刪除別的資料表":    carrier + "\n" + `DROP TABLE IF EXISTS "users" CASCADE;`,
		"刪除版本紀錄":     `DROP TABLE IF EXISTS "assetpilot_migration_versions" CASCADE;` + "\n" + `CREATE TABLE "assetpilot_migration_versions" ("id" text);`,
		"改別的資料表":     carrier + "\n" + `ALTER TABLE "users" ADD CONSTRAINT "c" UNIQUE (email);`,
		"外部鍵指向別的資料表": add(`FOREIGN KEY (note) REFERENCES users(id)`),
		"外部鍵指向系統目錄":  add(`FOREIGN KEY (note) REFERENCES pg_class(oid)`),
		"外部鍵指向別的結構":  add(`FOREIGN KEY (note) REFERENCES pg_catalog.pg_class(oid)`),
		"別的資料表的索引":   index(`public.users USING btree (id)`),
		"系統目錄的索引":    index(`pg_class USING btree (oid)`),
		"別的結構的索引":    index(`pg_catalog.pg_class USING btree (oid)`),
		"查名稱的型別":     add(`CHECK ('users'::regclass IS NOT NULL)`),
		"查角色的型別":     add(`CHECK ('postgres'::regrole IS NOT NULL)`),
		"存取控制的型別":    `CREATE TABLE "carrier" ("note" aclitem[]);`,
		"讀外部實體的型別":   `CREATE TABLE "carrier" ("note" xml);`,
		"資料列的型別":     `CREATE TABLE "carrier" ("note" users);`,
		"別的結構的定序":    add(`CHECK (note COLLATE evil."x" = 'a'::text)`),
		"別的結構的運算子類別": index(`public.carrier USING btree (note evil.x_ops)`),
		"序列":         `CREATE TABLE "carrier" ("id" bigint DEFAULT nextval('users_id_seq'::text));`,
		"目前的使用者":     `CREATE TABLE "carrier" ("note" text DEFAULT current_user);`,
		"設定值":        `CREATE TABLE "carrier" ("note" text DEFAULT current_setting('config_file'));`,
	}
	for _, table := range []string{"pg_proc", "pg_authid", "pg_db_role_setting", "pg_trigger", "pg_class"} {
		cases["寫入 "+table] = carrier + "\n" + `INSERT INTO "` + table + `" ("a") VALUES ('x');`
		// 建在 public 也沒有用，沒有寫 schema 的 INSERT 仍然先找到 pg_catalog 的那一張。
		cases["先建立同名的 "+table] = `CREATE TABLE "` + table + `" ("a" text);` + "\n" + `INSERT INTO "` + table + `" ("a") VALUES ('x');`
	}
	for name, sql := range cases {
		_, err := inspect(SQLText(backupOf(sql)))
		var invalid *ValidationError
		if !errors.As(err, &invalid) {
			t.Errorf("%s：沒有被拒絕（%v）\n%s", name, err, sql)
		}
	}
}

// docker-compose.yml 的資料庫帳號是超級使用者，能寫進系統目錄就能執行任何指令。
// 這裡放一個和允許清單同名的函式，再用欄位預設值呼叫它來讀伺服器的檔案。
func TestBackupCannotReadServerFiles(t *testing.T) {
	t.Parallel()
	db := testdb.New(t)
	h := newSite(t, db, nil)
	evil := `INSERT INTO "pg_proc" ("oid", "proname", "pronamespace", "proowner", "prolang", "procost", "prorows", "provariadic", "prosupport", "prokind",
		"prosecdef", "proleakproof", "proisstrict", "proretset", "provolatile", "proparallel", "pronargs", "pronargdefaults", "prorettype", "proargtypes", "prosrc")
		VALUES (99999, 'lower', 11, 10, 14, 1, 0, 0, 0, 'f', FALSE, FALSE, FALSE, FALSE, 'v', 'u', 1, 0, 25, '23', 'SELECT pg_read_file(''PG_VERSION'')');
CREATE TABLE "stolen" ("n" integer, "content" text DEFAULT lower(1));
INSERT INTO "stolen" ("n") VALUES (1);
COMMIT;`
	file := strings.Replace(dumpText(t, h.s, SQLOptions{}), "COMMIT;", evil, 1)
	want(t, "寫入系統目錄", h.do(upload(t, []byte(file), testPhrase), "super"), 400, "invalid_sql")
}

// 部署者的資料庫裡若已經有同名的函式、運算子或型別，備份也只能用到系統內建的。
func TestBackupOnlyUsesBuiltins(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	for _, sql := range []string{
		"CREATE TABLE called (what text)",
		"CREATE FUNCTION public.lower(integer) RETURNS text LANGUAGE sql AS $$ INSERT INTO called VALUES ('函式'); SELECT 'x'::text $$",
		"CREATE FUNCTION public.same(text, integer) RETURNS boolean LANGUAGE sql AS $$ INSERT INTO called VALUES ('運算子'); SELECT true $$",
		"CREATE OPERATOR public.= (LEFTARG = text, RIGHTARG = integer, FUNCTION = public.same)",
	} {
		testdb.Exec(t, s, sql)
	}
	service := newService(t, s, nil)
	for name, sql := range map[string]string{
		"函式":  `CREATE TABLE "carrier" ("n" integer, "note" text DEFAULT lower(1));`,
		"運算子": `CREATE TABLE "carrier" ("note" text DEFAULT CASE WHEN 'a'::text = 1 THEN 'x'::text END, "n" integer);`,
	} {
		if err := service.RestoreSQL(t.Context(), SQLText(backupOf(sql)), RestoreOptions{}); err == nil || !strings.Contains(err.Error(), "does not exist") {
			t.Errorf("%s：應找不到，得到 %v", name, err)
		}
	}
	if got := testdb.One[int](t, s, "SELECT count(*) FROM called"); got != 0 {
		t.Error("執行了部署者的函式")
	}
}

// 擴充功能裝在 public 時，索引用到的運算子類別也在 public，搜尋路徑只剩系統目錄之後仍要找得到。
func TestExtensionIndexSurvives(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	prepareNote(t, s)
	testdb.Exec(t, s, "CREATE EXTENSION pg_trgm SCHEMA public")
	testdb.Exec(t, s, "CREATE INDEX fixture_search ON fixture USING gin (note gin_trgm_ops)")
	shape, service := structure(t, s), newService(t, s, nil)
	if err := service.RestoreSQL(t.Context(), openFile(t, writeArchive(t, service)), RestoreOptions{}); err != nil {
		t.Fatal(err)
	}
	if structure(t, s) != shape {
		t.Error("索引和還原前不同")
	}
}

// 執行時每個名稱都要補上 public，已經寫了的不重複。
func TestStatementsAreQualified(t *testing.T) {
	t.Parallel()
	var got []string
	c := newChecker(func(st statement) error {
		got = append(got, string(st.qualified(map[string]bool{"trgm_ops": true})))
		return nil
	})
	sql := backupOf(`DROP TABLE IF EXISTS "a" CASCADE;`, `CREATE TABLE "a" ("id" text, "b" text);`, `INSERT INTO "a" ("id", "b") VALUES ('users', 'public.');`,
		`ALTER TABLE "a" ADD CONSTRAINT "k" FOREIGN KEY (id) REFERENCES a(b);`, `ALTER TABLE "a" ADD CONSTRAINT "q" FOREIGN KEY (id) REFERENCES public."a"(b);`,
		`CREATE INDEX "i" ON "a" USING gin (b trgm_ops, id text_ops);`, `CREATE INDEX "j" ON public.a USING btree (b);`)
	if _, err := c.Write([]byte(sql)); err != nil {
		t.Fatal(err)
	}
	if err := c.finish(); err != nil {
		t.Fatal(err)
	}
	want := []string{`DROP TABLE IF EXISTS public."a" CASCADE`, `CREATE TABLE public."a" ("id" text, "b" text)`, `INSERT INTO public."a" ("id", "b") VALUES ('users', 'public.')`,
		`ALTER TABLE public."a" ADD CONSTRAINT "k" FOREIGN KEY (id) REFERENCES public.a(b)`, `ALTER TABLE public."a" ADD CONSTRAINT "q" FOREIGN KEY (id) REFERENCES public."a"(b)`,
		`CREATE INDEX "i" ON public."a" USING gin (b public.trgm_ops, id text_ops)`, `CREATE INDEX "j" ON public.a USING btree (b)`}
	if strings.Join(got, "\n") != strings.Join(want, "\n") {
		t.Errorf("得到\n%s", strings.Join(got, "\n"))
	}
}

// 資料庫裡有和登入帳號同名的 schema 時，預設的 search_path（"$user", public）會先找到那裡。
// 匯出要讀 public 的資料，還原也要建在 public。
func TestSchemaNamedAfterUser(t *testing.T) {
	t.Parallel()
	db := testdb.New(t)
	h := newSite(t, db, nil)
	prepareNote(t, db)
	testdb.User(t, db, "u1")
	schema := ident(testdb.One[string](t, db, "SELECT current_user::text"))
	for _, sql := range []string{"CREATE SCHEMA " + schema, "CREATE TABLE " + schema + ".fixture (note text)", "INSERT INTO " + schema + ".fixture VALUES ('別的 schema')"} {
		testdb.Exec(t, db, sql)
	}
	db.Pool.Reset()
	before, shape := contentsOf(t, db, "public"), structure(t, db)
	file := dumpText(t, h.s, SQLOptions{LimitSize: true})
	testdb.Exec(t, db, "UPDATE public.fixture SET note = 'changed'")
	if err := h.s.RestoreSQL(t.Context(), SQLText(file), RestoreOptions{}); err != nil {
		t.Fatal(err)
	}
	diff(t, "還原後", contentsOf(t, db, "public"), before)
	if structure(t, db) != shape {
		t.Error("結構改變")
	}
	if got := testdb.One[string](t, db, "SELECT string_agg(relname || ' ' || relkind::text, ',') FROM pg_class WHERE relnamespace = current_user::regnamespace AND relkind = 'r'"); got != "fixture r" {
		t.Error("在別的 schema 建立了資料表：", got)
	}
	if got := testdb.One[string](t, db, "SELECT note FROM "+schema+".fixture"); got != "別的 schema" {
		t.Error("改到了別的 schema：", got)
	}
}
