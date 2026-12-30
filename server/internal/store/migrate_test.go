package store_test

import (
	"errors"
	"github.com/jackc/pgx/v5"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/db"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const versions = "assetpilot_migration_versions"

func environment(s *store.Store) config.Env {
	return config.FromMap(map[string]string{"DATABASE_URL": s.Pool.Config().ConnString()})
}

func cleared(t *testing.T) *store.Store {
	t.Helper()
	s := testdb.NewSize(t, 8)
	testdb.Exec(t, s, "DROP SCHEMA public CASCADE")
	testdb.Exec(t, s, "CREATE SCHEMA public")
	return s
}

// ours 是結構指紋，不含版本紀錄表。
func ours(t *testing.T, s *store.Store) string {
	t.Helper()
	var b strings.Builder
	for line := range strings.Lines(fingerprint(t, s)) {
		if !strings.Contains(line, versions) {
			b.WriteString(line)
		}
	}
	return b.String()
}

func applied(t *testing.T, s *store.Store) int {
	t.Helper()
	return testdb.One[int](t, s, "SELECT count(*) FROM "+versions+" WHERE version_id = 1 AND is_applied")
}

// CON-14：好幾個程式同時在空的資料庫啟動，結構與預設資料只建立一次，而且和 Node 建立的相同。
func TestMigrateCreatesOnce(t *testing.T) {
	t.Parallel()
	s := cleared(t)
	testdb.Together(6, func(int) {
		if err := s.Migrate(t.Context(), environment(s)); err != nil {
			t.Error(err)
		}
	})
	if ours(t, s) != db.Fingerprint {
		t.Error("建立的結構和 db/schema.sql 不同")
	}
	if extra, err := s.VerifySchema(t.Context()); err != nil || len(extra) > 0 {
		t.Error(extra, err)
	}
	node := testdb.New(t)
	for _, table := range []string{"keyring_control", "keyring_rotation_schedules", "keyring_rotation_settings", "restic_backup_settings", "system_settings", "web_push_scheduler_locks", "users"} {
		if got, want := testdb.One[int](t, s, "SELECT count(*) FROM "+table), testdb.One[int](t, node, "SELECT count(*) FROM "+table); got != want {
			t.Errorf("%s 有 %d 列，應為 %d 列", table, got, want)
		}
	}
	if n := applied(t, s); n != 1 {
		t.Errorf("版本登記了 %d 次", n)
	}
}

// 從 v6 換過來的資料庫只多一張版本紀錄表，資料與結構都不變，重複啟動也一樣。
func TestMigrateKeepsExistingData(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	testdb.User(t, s, "u1")
	testdb.Exec(t, s, "CREATE TABLE my_notes (id int)") // 部署者自己加的
	before := fingerprint(t, s)
	for range 2 {
		if err := s.Migrate(t.Context(), environment(s)); err != nil {
			t.Fatal(err)
		}
	}
	if ours(t, s) != before || applied(t, s) != 1 || testdb.One[int](t, s, "SELECT count(*) FROM users") != 1 {
		t.Error("既有的資料庫被改動")
	}
}

func TestUpgradeGrants(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "u")
	testdb.Exec(t, s, "ALTER TABLE mcp_credentials DROP COLUMN read_tools")
	testdb.Exec(t, s, "ALTER TABLE mcp_oauth_connections DROP COLUMN read_tools, DROP COLUMN expires_at")
	testdb.Exec(t, s, `INSERT INTO mcp_oauth_connections(user_id,client_id,client_name,first_connected_at,last_used_at,allow_create,allow_update_note) VALUES ('u','c','AI',1,2,1,0)`)
	for range 2 {
		if err := s.Migrate(t.Context(), environment(s)); err != nil {
			t.Fatal(err)
		}
		if !testdb.One[bool](t, s, `SELECT read_tools='*' AND expires_at=0 AND allow_create=1 AND allow_update_note=0 FROM mcp_oauth_connections WHERE user_id='u' AND client_id='c'`) {
			t.Fatal("升級改變既有權限")
		}
	}
}

// ADM-07：結構不符時停止，連版本紀錄表都不建立。
func TestMigrateRefusesOtherStructure(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	testdb.Exec(t, s, "ALTER TABLE accounts DROP COLUMN sort_order")
	before := fingerprint(t, s)
	var schema *store.SchemaError
	if err := s.Migrate(t.Context(), environment(s)); !errors.As(err, &schema) || len(schema.Missing) != 1 {
		t.Errorf("得到 %v", err)
	}
	if fingerprint(t, s) != before {
		t.Error("結構不符仍改動了資料庫")
	}
}

// 建立到一半失敗時不留下任何一張表，排除原因後重新啟動就能完成。
func TestMigrateIsAllOrNothing(t *testing.T) {
	t.Parallel()
	s := cleared(t)
	testdb.Exec(t, s, "CREATE TABLE web_push_vapid_config (id int)") // 名稱相同，建到這張表時會失敗
	if err := s.Migrate(t.Context(), environment(s)); err == nil || !strings.Contains(err.Error(), "web_push_vapid_config") {
		t.Fatalf("得到 %v", err)
	}
	if n := testdb.One[int](t, s, "SELECT count(*) FROM pg_tables WHERE schemaname = 'public' AND tablename NOT IN ('web_push_vapid_config', '"+versions+"')"); n != 0 || applied(t, s) != 0 {
		t.Errorf("留下 %d 張資料表", n)
	}
	testdb.Exec(t, s, "DROP TABLE web_push_vapid_config")
	if err := s.Migrate(t.Context(), environment(s)); err != nil || ours(t, s) != db.Fingerprint {
		t.Errorf("重新啟動後仍沒有建好：%v", err)
	}
}

// 升級之後退回上一版，在上一版還原升級前的備份，再升級：版本紀錄說做過了，欄位卻不在，要自己補上。
func TestMigrateRepairsAfterOldRestore(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	if err := s.Migrate(t.Context(), environment(s)); err != nil {
		t.Fatal(err)
	}
	testdb.Exec(t, s, "ALTER TABLE users DROP COLUMN email_verified_at") // 上一版還原後的樣子
	testdb.Exec(t, s, "ALTER TABLE user_settings DROP COLUMN push_ledger")
	testdb.Exec(t, s, "ALTER TABLE ledger_invitations DROP COLUMN notified_at, DROP COLUMN reminded_at, DROP COLUMN declined_at")
	testdb.Exec(t, s, "DROP TABLE push_devices")
	if err := s.Migrate(t.Context(), environment(s)); err != nil {
		t.Fatal(err)
	}
	if _, err := s.VerifySchema(t.Context()); err != nil {
		t.Error(err)
	}
	testdb.Exec(t, s, "ALTER TABLE accounts DROP COLUMN sort_order") // 補不回來的仍要在啟動檢查時停下來
	if err := s.Migrate(t.Context(), environment(s)); err != nil {
		t.Fatal(err)
	}
	if _, err := s.VerifySchema(t.Context()); err == nil || !strings.Contains(err.Error(), "accounts.sort_order") {
		t.Errorf("得到 %v", err)
	}
}

// 升級時只有「用 Google 登入建立的 Gmail 帳號」能確定信箱是本人的，其他都要等下次登入或信裡的連結。
// 還有 LINE 登入的時候建立的不算：那時的信箱沒有驗證過，解除綁定以後和 Google 建立的看起來一樣。
func TestUpgradeConfirmsOnlyCertainEmails(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	if err := s.Migrate(t.Context(), environment(s)); err != nil {
		t.Fatal(err)
	}
	for id, change := range map[string]string{
		"google":   "email = 'Mom@Gmail.com', password_hash = 'disabled:x', google_id = 'g1'",
		"password": "email = 'a@gmail.com', password_hash = '$2b$10$x', google_id = 'g2'", // 用密碼註冊，後來才綁 Google
		"unlinked": "email = 'b@gmail.com', password_hash = 'disabled:x'",
		"line":     "email = 'c@gmail.com', password_hash = 'disabled:x', google_id = 'g3', line_id = 'L'",
		"custom":   "email = 'd@example.test', password_hash = 'disabled:x', google_id = 'g4'",
		"similar":  "email = 'e@notgmail.com', password_hash = 'disabled:x', google_id = 'g5'",
		"domain":   "email = 'f@gmail.com.example.test', password_hash = 'disabled:x', google_id = 'g6'",
		"earlier":  "email = 'g@gmail.com', password_hash = 'disabled:x', google_id = 'g7', created_at = '2026-11-20'",
		"undated":  "email = 'h@gmail.com', password_hash = 'disabled:x', google_id = 'g8', created_at = NULL",
		"exline":   "email = 'i@gmail.com', password_hash = 'disabled:x', google_id = 'g9'", // 比較晚才更新的站台，之後仍有人用 LINE 登入過
	} {
		testdb.User(t, s, id)
		testdb.Exec(t, s, "UPDATE users SET created_at = '2026-12-01' WHERE id = $1", id)
		testdb.Exec(t, s, "UPDATE users SET "+change+" WHERE id = $1", id)
	}
	testdb.Exec(t, s, "INSERT INTO login_audit_logs (id, user_id, email, login_at, ip_address, login_method) VALUES ('l', 'exline', '', 1, '', 'line'), ('g', 'google', '', 1, '', 'google')")
	for range 2 { // 重複執行也一樣
		if err := s.InTx(t.Context(), func(tx pgx.Tx) error { return store.ApplyUpgrades(t.Context(), tx) }); err != nil {
			t.Fatal(err)
		}
	}
	if got := testdb.One[string](t, s, "SELECT string_agg(id, ' ' ORDER BY id) FROM users WHERE email_verified_at > 0"); got != "google" {
		t.Errorf("證明過的是 %q", got)
	}
}
