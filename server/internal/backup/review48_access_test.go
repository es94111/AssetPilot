package backup

import (
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 48 號審查：部署者替資料表開啟的資料列安全性（RLS）與收回的權限，還原後都不見了。
// Supabase 的 public 資料表預設可以從公開的 Data API 讀取，靠這兩項擋住。測試失敗代表問題存在。
func TestReview48RestoreDropsRowSecurity(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	testdb.Exec(t, s, "ALTER TABLE users ENABLE ROW LEVEL SECURITY")
	testdb.Exec(t, s, "ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT ON TABLES TO PUBLIC") // Supabase 對 anon 的預設
	testdb.Exec(t, s, "REVOKE ALL ON users FROM PUBLIC")
	state := func() (bool, bool) {
		return testdb.One[bool](t, s, "SELECT relrowsecurity FROM pg_class WHERE oid = 'users'::regclass"),
			testdb.One[bool](t, s, "SELECT coalesce(relacl::text LIKE '%{=r/%' OR relacl::text LIKE '%,=r/%', false) FROM pg_class WHERE oid = 'users'::regclass")
	}
	if secured, open := state(); !secured || open {
		t.Fatal("準備的狀態不對：", secured, open)
	}
	service := newService(t, s, nil)
	if err := service.RestoreSQL(t.Context(), SQLText(dumpText(t, service, SQLOptions{})), RestoreOptions{}); err != nil {
		t.Fatal(err)
	}
	if secured, open := state(); !secured || open {
		t.Errorf("還原後 users 的資料列安全性=%v，所有人可讀=%v", secured, open)
	}
}
