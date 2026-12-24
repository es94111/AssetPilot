package keyrotation

import (
	"encoding/base64"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/backup"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 對應 tests/lib/keyMigration.test.ts 的 transformBackupRow。
func TestTransformRow(t *testing.T) {
	row := func(table string, columns ...string) *backup.Row {
		r := &backup.Row{Table: table, Columns: columns}
		for range columns {
			r.Values = append(r.Values, []byte("9"))
		}
		return r
	}
	for _, table := range []string{"keyring_keys", "keyring_control", "user_photo_keys", "invos_connections", "keyring_rotations", "keyring_rotation_readiness", "keyring_rotation_instances"} {
		if transformRow(row(table, "id")) {
			t.Errorf("%s 不能匯出", table)
		}
	}
	for table, want := range map[string]string{
		"webhook_subscriptions": "id=9 secret_encrypted= url=9", "accounts": "id=9 secret_encrypted=9 url=9",
	} {
		r := row(table, "id", "secret_encrypted", "url")
		if !transformRow(r) || text(r) != want {
			t.Errorf("%s 得到 %s", table, text(r))
		}
	}
	r := row("keyring_rotation_schedules", "purpose", "enabled", "last_rotation_id", "retry_count", "retry_after", "last_error_code", "last_error_at")
	if want := "purpose=9 enabled=9 last_rotation_id= retry_count=0 retry_after=0 last_error_code= last_error_at=0"; !transformRow(r) || text(r) != want {
		t.Errorf("得到 %s", text(r))
	}
}

func text(r *backup.Row) string {
	var parts []string
	for i, name := range r.Columns {
		parts = append(parts, name+"="+string(r.Values[i]))
	}
	return strings.Join(parts, " ")
}

type nodeStats struct {
	PhotoDEKs      int `json:"photoDeks"`
	WebhookSecrets int `json:"webhookSecrets"`
}

func export(t *testing.T, r *replica, key []byte) string {
	t.Helper()
	path := filepath.Join(t.TempDir(), "move.apm")
	f := must(os.Create(path))(t)
	stats := must(r.ExportMigration(t.Context(), f, key))(t)
	ok(t, f.Close())
	if stats.PhotoDEKs != testdb.One[int](t, r.d.Store, "SELECT count(*) FROM user_photo_keys") || stats.SQLBytes == 0 {
		t.Errorf("匯出 %+v", stats)
	}
	return path
}

func load(t *testing.T, r *replica, path string, key []byte, dir string) (MigrationStats, error) {
	t.Helper()
	f := must(os.Open(path))(t)
	defer func() { _ = f.Close() }()
	return r.ImportMigration(t.Context(), f, must(f.Stat())(t).Size(), key, dir)
}

// 兩邊匯出的搬遷包，由另一邊匯入到新的部署後，每一筆都用新的金鑰環加密而且讀得到。
func TestMigrationBetweenNodeAndGo(t *testing.T) {
	key := must(base64.StdEncoding.DecodeString(random()))(t)
	encodedKey := base64.StdEncoding.EncodeToString(key)
	check := func(t *testing.T, target *replica, want *data, stats nodeStats) {
		t.Helper()
		if stats != (nodeStats{120, 120}) {
			t.Errorf("匯入 %+v", stats)
		}
		target.readable(want)
		s := target.d.Store
		if n := testdb.One[int](t, s, "SELECT count(*) FROM keyring_keys"); n != 3 {
			t.Errorf("新的金鑰環有 %d 把金鑰", n)
		}
		if got := testdb.One[string](t, s, "SELECT last_rotation_id || retry_count FROM keyring_rotation_schedules WHERE purpose = 'photo'"); got != "0" {
			t.Errorf("舊的輪替紀錄沒有清掉：%s", got)
		}
	}
	prepare := func(t *testing.T) (*replica, vars, *data) {
		t.Helper()
		s, env := testdb.New(t), newVars()
		r := start(t, s, env)
		want := r.fill(120)
		testdb.Exec(t, s, "UPDATE keyring_rotation_schedules SET last_rotation_id = 'x', retry_count = 2")
		return r, env, want
	}
	fresh := func() vars {
		return vars{"KEYRING_ENABLE": "true", "KEYRING_ROOT_KEK": random(), "JWT_SECRET": "jwt-" + random(), "API_TOKEN_ENCRYPTION_KEY": random()}
	}
	t.Run("Go 匯出，Go 匯入", func(t *testing.T) {
		t.Parallel()
		r, _, want := prepare(t)
		target := start(t, testdb.New(t), fresh())
		stats := must(load(t, target, export(t, r, key), key, t.TempDir()))(t)
		check(t, target, want, nodeStats{stats.PhotoDEKs, stats.WebhookSecrets})
	})
	t.Run("Node 匯出，Go 匯入", func(t *testing.T) {
		t.Parallel()
		r, env, want := prepare(t)
		path := filepath.Join(t.TempDir(), "node.apm")
		node(t, r.d.Store, env, step{"do": "export", "path": path, "key": encodedKey})
		target := start(t, testdb.New(t), fresh())
		stats := must(load(t, target, path, key, t.TempDir()))(t)
		check(t, target, want, nodeStats{stats.PhotoDEKs, stats.WebhookSecrets})
	})
	t.Run("Go 匯出，Node 匯入", func(t *testing.T) {
		t.Parallel()
		r, _, want := prepare(t)
		s, env := testdb.New(t), fresh()
		out := node(t, s, env, step{"do": "import", "path": export(t, r, key), "key": encodedKey, "dir": t.TempDir()})
		check(t, start(t, s, env), want, into[nodeStats](t, out[0]))
	})
}

func TestMigrationFailures(t *testing.T) {
	key := must(base64.StdEncoding.DecodeString(random()))(t)
	source := start(t, testdb.New(t), newVars())
	source.fill(3)
	path := export(t, source, key)

	t.Run("途中失敗時還原成匯入前的樣子", func(t *testing.T) {
		s := testdb.New(t)
		target := start(t, s, newVars())
		want := target.fill(4)
		dir := t.TempDir()
		target.without("SET secret_encrypted = $1", "SET secret_encrypted = $1 || 'x'") // 寫進去的內容和預期不同
		_, err := load(t, target, path, key, dir)
		if err == nil || !strings.Contains(err.Error(), "匯入失敗，已還原至匯入前狀態（"+dir) || !strings.Contains(err.Error(), "secret 不一致") {
			t.Fatalf("得到 %v", err)
		}
		target.readable(want)
		if files := must(os.ReadDir(dir))(t); len(files) != 1 || must(files[0].Info())(t).Mode().Perm() != 0o600 {
			t.Errorf("匯入前的副本 %v", files)
		}
	})
	t.Run("沒有設定 root KEK 時什麼都不做", func(t *testing.T) {
		s, dir := testdb.New(t), t.TempDir()
		target := start(t, s, newVars())
		want := target.fill(2)
		env := target.d.Env
		target.d.Env = config.FromMap(nil)
		_, err := load(t, target, path, key, dir)
		target.d.Env = env
		if err == nil || err.Error() != "必須設定新的 KEYRING_ROOT_KEK 才能匯入" || len(must(os.ReadDir(dir))(t)) != 0 {
			t.Errorf("得到 %v", err)
		}
		target.readable(want)
	})
	t.Run("解不開的資料中止匯出", func(t *testing.T) {
		for damage, want := range map[string]string{
			"UPDATE webhook_subscriptions SET secret_encrypted = 'x' WHERE id = 'w0001'": "無法解密 Webhook w0001 的 secret，匯出中止",
			"UPDATE user_photo_keys SET tag = iv WHERE user_id = 'p0001'":                "無法解密使用者 p0001 的照片金鑰，匯出中止",
		} {
			s := testdb.New(t)
			r := start(t, s, newVars())
			r.fill(3)
			testdb.Exec(t, s, damage)
			f := must(os.Create(filepath.Join(t.TempDir(), "x")))(t)
			if _, err := r.ExportMigration(t.Context(), f, key); err == nil || err.Error() != want {
				t.Errorf("得到 %v，應為 %s", err, want)
			}
			_ = f.Close()
		}
	})
	// 解密之後、讀取快照之前新增的 Webhook，搬遷包裡會有資料列卻沒有密鑰，所以不能算成功。
	t.Run("匯出途中新增密鑰", func(t *testing.T) {
		s := testdb.New(t)
		r := start(t, s, newVars())
		r.fill(3)
		kid := must(r.Preview(t.Context(), keyring.PurposeAPIToken))(t).ActiveKID
		r.once(kid, func() { addWebhook(t, s, "a-new-one", "whsec_new-secret", "v1.x.y") })
		f := must(os.Create(filepath.Join(t.TempDir(), "x")))(t)
		defer func() { _ = f.Close() }()
		if _, err := r.ExportMigration(t.Context(), f, key); err == nil || !strings.Contains(err.Error(), "請重新匯出") {
			t.Errorf("得到 %v", err)
		}
	})
}
