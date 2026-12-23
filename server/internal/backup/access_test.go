package backup

import (
	"context"
	"errors"
	"fmt"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// role 建立一個測試結束後刪除的資料庫角色。角色屬於整個伺服器，所以用不重複的名稱。
func role(t testing.TB, s *store.Store, options string) string {
	t.Helper()
	name := "ap_" + ids.New()[:12]
	testdb.Exec(t, s, "CREATE ROLE "+name+" "+options)
	t.Cleanup(func() {
		ctx := context.Background()
		conn, err := pgx.Connect(ctx, databaseURL(s))
		if err != nil {
			t.Error(err)
			return
		}
		defer func() { _ = conn.Close(ctx) }()
		for _, sql := range []string{"DROP OWNED BY " + name + " CASCADE", "DROP ROLE " + name} {
			if _, err := conn.Exec(ctx, sql); err != nil {
				t.Error(err)
			}
		}
	})
	return name
}

// secrets 是一張表的完整設定，擁有者以外的都轉成文字比較。
func secrets(t testing.TB, s *store.Store) string {
	t.Helper()
	return testdb.One[string](t, s, `SELECT string_agg(concat_ws(' ', c.relname, pg_get_userbyid(c.relowner), c.relrowsecurity, c.relforcerowsecurity,
		(SELECT string_agg(concat_ws(':', a.grantee::regrole, a.privilege_type, a.is_grantable), ',' ORDER BY a.grantee, a.privilege_type) FROM aclexplode(coalesce(c.relacl, acldefault('r', c.relowner))) a),
		(SELECT string_agg(t.attname || t.attacl::text, ',' ORDER BY t.attnum) FROM pg_attribute t WHERE t.attrelid = c.oid AND t.attacl IS NOT NULL),
		(SELECT string_agg(concat_ws(':', p.polname, p.polcmd, p.polpermissive, p.polroles::text, pg_get_expr(p.polqual, p.polrelid), pg_get_expr(p.polwithcheck, p.polrelid)), ',' ORDER BY p.polname)
		 FROM pg_policy p WHERE p.polrelid = c.oid)), E'\n' ORDER BY c.relname)
		FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r'`)
}

// Supabase 的 public 資料表預設可以從公開的 Data API 讀取，靠收回權限和資料列安全性擋住。
// 還原會重建資料表，這些設定要原樣保留，預設權限也不能多給。
func TestRestoreKeepsAccessRules(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	anon, reader := role(t, s, "NOLOGIN"), role(t, s, "NOLOGIN")
	for _, sql := range []string{
		"GRANT USAGE ON SCHEMA public TO " + anon + ", " + reader,
		"GRANT SELECT ON categories TO " + anon,
		"ALTER TABLE users ENABLE ROW LEVEL SECURITY",
		"ALTER TABLE accounts ENABLE ROW LEVEL SECURITY", "ALTER TABLE accounts FORCE ROW LEVEL SECURITY",
		"CREATE POLICY \"自己的 帳戶\" ON accounts AS RESTRICTIVE FOR UPDATE TO " + reader + ", " + anon + " USING (user_id = current_user) WITH CHECK (EXISTS (SELECT 1 FROM users u WHERE u.id = accounts.user_id))",
		"CREATE POLICY everyone ON users FOR SELECT USING (is_active = 1)",
		"GRANT SELECT (id, name) ON accounts TO " + reader, "GRANT UPDATE ON transactions TO " + reader + " WITH GRANT OPTION",
		"REVOKE DELETE ON budgets FROM assetpilot",
		"ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT ON TABLES TO PUBLIC, " + anon, // 之後新建的資料表都公開
	} {
		testdb.Exec(t, s, sql)
	}
	before := secrets(t, s)
	service := newService(t, s, nil)
	if err := service.RestoreSQL(t.Context(), SQLText(dumpText(t, service, SQLOptions{})), RestoreOptions{}); err != nil {
		t.Fatal(err)
	}
	if after := secrets(t, s); after != before {
		a, b := strings.Split(after, "\n"), strings.Split(before, "\n")
		for i := range min(len(a), len(b)) {
			if a[i] != b[i] {
				t.Errorf("還原後 %s\n還原前 %s", a[i], b[i])
			}
		}
	}
	for table, want := range map[string]bool{"users": false, "accounts": false, "transactions": false, "categories": true} {
		if got := testdb.One[bool](t, s, "SELECT has_table_privilege($1, 'public.' || $2, 'SELECT')", anon, table); got != want {
			t.Errorf("公開角色能不能讀 %s：%t，應為 %t", table, got, want)
		}
	}
}

// 正式環境的帳號通常不是最高權限，只擁有自己的資料表。
func TestRestoreAsTableOwner(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	app := role(t, s, "LOGIN PASSWORD 'fixture'")
	testdb.Exec(t, s, "GRANT ALL ON SCHEMA public TO "+app)
	testdb.Exec(t, s, `DO $$ DECLARE r record; BEGIN
		FOR r IN SELECT relname FROM pg_class WHERE relnamespace = 'public'::regnamespace AND relkind = 'r' LOOP
			EXECUTE format('ALTER TABLE %I OWNER TO `+app+`', r.relname); EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY', r.relname);
		END LOOP;
		FOR r IN SELECT oid::regprocedure AS name FROM pg_proc WHERE pronamespace = 'public'::regnamespace LOOP
			EXECUTE format('ALTER FUNCTION %s OWNER TO `+app+`', r.name);
		END LOOP; END $$`)
	testdb.User(t, s, "u1")
	c := s.Pool.Config().ConnConfig
	url := fmt.Sprintf("postgres://%s:fixture@%s:%d/%s", app, c.Host, c.Port, c.Database)
	limited, err := store.OpenTimeout(t.Context(), url, 3, 10*time.Second)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(limited.Pool.Close)
	before, data := secrets(t, s), contents(t, s)
	service := newService(t, limited, map[string]string{"DATABASE_URL": url})
	if err := service.RestoreSQL(t.Context(), SQLText(dumpText(t, service, SQLOptions{LimitSize: true})), RestoreOptions{}); err != nil {
		t.Fatal(err)
	}
	if secrets(t, s) != before {
		t.Error("還原後的權限或資料列安全性不同")
	}
	diff(t, "還原後", contents(t, s), data)
}

// 部署者自己加的檢視表、觸發器與外部鍵會跟著資料表一起被刪掉，備份裡沒有，所以要先說明，不能默默弄丟。
func TestRestoreRefusesToDropExtras(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	service := newService(t, s, nil)
	sql := dumpText(t, service, SQLOptions{})
	for _, statement := range []string{
		"CREATE SCHEMA report", "CREATE VIEW report.people AS SELECT id FROM users",
		"CREATE FUNCTION touch() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN RETURN NEW; END'",
		"CREATE TRIGGER touched BEFORE UPDATE ON accounts FOR EACH ROW EXECUTE FUNCTION touch()",
		"CREATE TABLE report.notes (user_id text CONSTRAINT owner REFERENCES users(id))",
	} {
		testdb.Exec(t, s, statement)
	}
	shape := structure(t, s)
	err := service.RestoreSQL(t.Context(), SQLText(sql), RestoreOptions{})
	var refused *RefusedError
	if !errors.As(err, &refused) {
		t.Fatal(err)
	}
	for _, name := range []string{"檢視表 report.people", "觸發器 touched（資料表 accounts）", "外部鍵 owner（資料表 report.notes）"} {
		if !strings.Contains(refused.Message, name) {
			t.Errorf("沒有列出%s：%s", name, refused.Message)
		}
	}
	if strings.Count(refused.Message, "、") != 2 {
		t.Error("列出了不會消失的東西：", refused.Message)
	}
	if structure(t, s) != shape || !testdb.One[bool](t, s, "SELECT to_regclass('report.people') IS NOT NULL") {
		t.Error("拒絕後資料庫改變了")
	}
}
