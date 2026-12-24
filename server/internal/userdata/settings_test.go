package userdata_test

import (
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapp"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 部署者替資料庫設定的顯示參數不能改變完整備份，也不能影響還原。
// 個人資料只有文字、整數與 NUMERIC，讀取時也不靠資料庫的文字格式，所以不必另外固定設定。
func TestBundleUnderDeployerSettings(t *testing.T) {
	t.Parallel()
	change := func(s *store.Store) {
		name := pgx.Identifier{s.Pool.Config().ConnConfig.Database}.Sanitize()
		for _, setting := range []string{
			"quote_all_identifiers = on", "standard_conforming_strings = off", "extra_float_digits = 0", "DateStyle = 'SQL, DMY'",
			"IntervalStyle = sql_standard", "TimeZone = 'Asia/Taipei'", "bytea_output = escape", "client_encoding = BIG5",
			"array_nulls = off", "xmloption = document", "row_security = off", "default_transaction_isolation = 'repeatable read'",
		} {
			if setting == "standard_conforming_strings = off" && !testdb.StringRules(t, s) {
				continue
			}
			testdb.Exec(t, s, "ALTER DATABASE "+name+" SET "+setting)
		}
		s.Pool.Reset() // 設定只對新的連線有效
		if got := testdb.One[string](t, s, "SELECT current_setting('extra_float_digits')"); got != "0" {
			t.Fatal("設定沒有生效")
		}
	}
	s, photos := source(t)
	testdb.Exec(t, s, `INSERT INTO accounts (id, user_id, name, initial_balance) VALUES ('precise', 'source', 'a\b''c 🙂', 0.12345678901234567890123)`)
	open := func(s *store.Store, photos string) *testapp.App {
		return testapp.New(t, s, testapp.Options{Env: map[string]string{"TRANSACTION_PHOTO_LOCAL_DIR": photos}})
	}
	a := open(s, photos)
	plain := a.Do("source", "GET", bundlePath, nil).Body.Bytes()
	change(s)
	w := a.Do("source", "GET", bundlePath, nil)
	if w.Code != 200 {
		t.Fatalf("匯出得到 %d %.300s", w.Code, w.Body)
	}
	compareZips(t, w.Body.Bytes(), plain)

	usual, changed := target(t), target(t)
	change(changed)
	for _, to := range []*store.Store{usual, changed} {
		if code, got := restore(t, open(to, t.TempDir()), "target", "", plain); code != 200 || got.PerTable["accounts"]["inserted"] == 0 {
			t.Fatalf("還原得到 %d %+v", code, got)
		}
	}
	same(t, changed, usual)
}
