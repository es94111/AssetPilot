package backup

import (
	"archive/tar"
	"encoding/json"
	"errors"
	"io"
	"io/fs"
	"maps"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"

	"filippo.io/age"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/sealed"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func newBackupKey(t *testing.T) *age.HybridIdentity {
	t.Helper()
	key, err := age.GenerateHybridIdentity()
	if err != nil {
		t.Fatal(err)
	}
	return key
}

// folder 是最近一份快照在備份庫裡的內容。
func (r *resticSite) folder() string {
	saved := r.files.list()[0]
	return filepath.Join(r.files.path("data"), saved.ID, saved.Paths[0])
}

func filesIn(t *testing.T, dir string) map[string]string {
	t.Helper()
	out := map[string]string{}
	if err := filepath.WalkDir(dir, func(file string, e fs.DirEntry, err error) error {
		if err != nil || e.IsDir() {
			return err
		}
		b, err := os.ReadFile(file)
		name, _ := filepath.Rel(dir, file)
		out[name] = string(b)
		return err
	}); err != nil {
		t.Fatal(err)
	}
	return out
}

func unseal(t *testing.T, content string, key age.Identity) map[string]string {
	t.Helper()
	r, err := age.Decrypt(strings.NewReader(content), key)
	if err != nil {
		t.Fatal(err)
	}
	out := map[string]string{}
	for files := tar.NewReader(r); ; {
		h, err := files.Next()
		if errors.Is(err, io.EOF) {
			return out
		}
		if err != nil {
			t.Fatal(err)
		}
		if h.Typeflag == tar.TypeReg {
			b, err := io.ReadAll(files)
			if err != nil {
				t.Fatal(err)
			}
			out[h.Name] = string(b)
		}
	}
}

// 設定備份公鑰以後，只拿到備份庫密語的人看不到任何設定、金鑰與憑證。
// 用私鑰解開後放回同一個資料夾，要和沒上鎖的備份完全相同。
func TestResticSealed(t *testing.T) {
	t.Parallel()
	key, db, outside := newBackupKey(t), testdb.New(t), filepath.Join(t.TempDir(), "client.key")
	take := func(recipient string) (*resticSite, map[string]string) {
		r := newResticSite(t, db, map[string]string{
			sealed.RecipientVar: recipient, "INVOS_CONNECTION_ENCRYPTION_KEY": "secret-invos", "APPLE_PRIVATE_KEY": "secret-apple", "NODE_EXTRA_CA_CERTS": outside,
		})
		r.write(outside, "secret-client-key")
		for name, content := range map[string]string{
			".env": "SMTP_PASSWORD=secret-smtp\nUNRELATED=secret-unrelated\n", ".env.generated-secrets": "J=secret-gen\n",
			".env.generated-secrets.7.01234567-89ab-4cde-8f01-23456789abcd.tmp": "JWT_SECRET=secret-generated",
			".env.bak": "JWT_SECRET=secret-bak", "SSL/Origin Certificates/server.key": "secret-tls", "assetpilot.apm.key": "secret-migration",
			"unknown/file": "secret-unknown", "backups/keys.txt": "secret-in-backups",
			"backups/before-migration-1.sql": "database copy", "backups/before-restore-20260101000000.sql": "older database copy",
		} {
			r.write(filepath.Join(r.data, name), content)
		}
		r.write(filepath.Join(r.photos, "old.enc"), "photo copy")
		if got := r.status().SecretsSealed; got != (recipient != "") {
			t.Errorf("後台顯示的上鎖狀態是 %v", got)
		}
		r.request(202)
		r.tick()
		r.noStage()
		if last := r.status().LastRun; last.Status != "success" {
			t.Fatalf("備份沒有成功：%+v", last)
		}
		return r, filesIn(t, r.folder())
	}
	testdb.User(t, db, "owner")
	r, locked := take(key.Recipient().String())
	for name, content := range locked {
		for _, secret := range []string{"secret-", r.s.d.Env.Get("PHOTO_MASTER_KEY"), r.s.d.Env.Get("DATABASE_URL"), "photo-secret"} {
			if secret != "" && strings.Contains(content, secret) {
				t.Errorf("%s 看得到 %s", name, secret)
			}
		}
	}
	want := []string{"data/backups/before-migration-1.sql", "data/backups/before-restore-20260101000000.sql", "data/photos/old.enc", "database.dump", "deployment.json", "manifest.json", "secrets.tar.age"}
	if got := slices.Sorted(maps.Keys(locked)); !slices.Equal(got, want) {
		t.Errorf("快照的檔案是 %v，應為 %v", got, want)
	}

	// 沒上鎖的那一份只說明要用哪一把私鑰、裡面有哪些設定。
	var plain deployment
	if err := json.Unmarshal([]byte(locked["deployment.json"]), &plain); err != nil {
		t.Fatal(err)
	}
	if plain.Sealed == nil || plain.Sealed.File != sealedFile || plain.Sealed.Recipient != key.Recipient().String() || len(plain.FileEnvironment)+len(plain.RuntimeEnvironment) != 0 {
		t.Fatalf("沒有說明怎麼打開：%s", locked["deployment.json"])
	}
	for _, name := range []string{"PHOTO_MASTER_KEY", "INVOS_CONNECTION_ENCRYPTION_KEY", "SMTP_PASSWORD", sealed.RecipientVar} {
		if !slices.Contains(plain.Sealed.Names, name) {
			t.Errorf("清單少了 %s", name)
		}
	}

	opened := unseal(t, locked[sealedFile], key)
	delete(locked, sealedFile)
	maps.Copy(locked, opened)
	var full deployment
	if err := json.Unmarshal([]byte(locked["deployment.json"]), &full); err != nil {
		t.Fatal(err)
	}
	if full.Sealed != nil || full.RuntimeEnvironment["INVOS_CONNECTION_ENCRYPTION_KEY"] != "secret-invos" || full.FileEnvironment["SMTP_PASSWORD"] != "secret-smtp" {
		t.Errorf("解開後的設定不完整：%s", locked["deployment.json"])
	}
	if strings.Contains(locked["deployment.json"], "secret-unrelated") {
		t.Error("備份了不相關的設定")
	}
	_, open := take("")
	names := func(files map[string]string) []string { return slices.Sorted(maps.Keys(files)) }
	if !slices.Equal(names(locked), names(open)) {
		t.Errorf("解開後的檔案是 %v，沒上鎖的備份是 %v", names(locked), names(open))
	}
	for name, content := range open {
		if name != "deployment.json" && name != "manifest.json" && locked[name] != content {
			t.Errorf("解開後的 %s 和沒上鎖的備份不同", name)
		}
	}
}

// 公鑰填錯時要失敗。照舊寫成明文的話，管理員會以為已經上鎖。
func TestResticSealedWrongRecipient(t *testing.T) {
	t.Parallel()
	r := newResticSite(t, testdb.New(t), nil)
	r.seed()
	env := map[string]string{sealed.RecipientVar: "AGE-SECRET-KEY-PQ-1WRONG"}
	for _, name := range r.s.d.Env.Names() {
		env[name] = r.s.d.Env.Get(name)
	}
	r.s.d.Env = config.FromMap(env)
	if r.status().SecretsSealed {
		t.Error("公鑰無效時不能顯示已上鎖")
	}
	r.request(202)
	r.tick()
	r.noStage()
	last := r.status().LastRun
	if last.Status != "failed" || last.ErrorCode == nil || *last.ErrorCode != "invalid_backup_recipient" {
		t.Errorf("得到 %+v", last)
	}
	if n := len(r.files.list()); n != 0 {
		t.Errorf("留下 %d 份快照", n)
	}
}

// 照片資料夾設成資料目錄本身或它的上一層時，不能因此讓所有檔案都不上鎖。
func TestResticSealedPhotosAroundData(t *testing.T) {
	t.Parallel()
	key, db := newBackupKey(t), testdb.New(t)
	testdb.User(t, db, "owner")
	for _, up := range []bool{false, true} {
		r := newResticSite(t, db, map[string]string{sealed.RecipientVar: key.Recipient().String()})
		env := map[string]string{}
		for _, name := range r.s.d.Env.Names() {
			env[name] = r.s.d.Env.Get(name)
		}
		env["TRANSACTION_PHOTO_LOCAL_DIR"] = r.data
		if up {
			env["TRANSACTION_PHOTO_LOCAL_DIR"] = filepath.Dir(r.data)
		}
		r.s.d.Env = config.FromMap(env)
		r.write(filepath.Join(r.data, "SSL", "server.key"), "secret-tls")
		r.request(202)
		r.tick()
		for name, content := range filesIn(t, r.folder()) {
			if strings.Contains(content, "secret-tls") {
				t.Errorf("上一層 %v：%s 看得到憑證的私鑰", up, name)
			}
		}
	}
}

// 憑證放在照片資料夾裡時也要上鎖。
func TestResticSealedTLSAmongPhotos(t *testing.T) {
	t.Parallel()
	key, db := newBackupKey(t), testdb.New(t)
	testdb.User(t, db, "owner")
	r := newResticSite(t, db, map[string]string{sealed.RecipientVar: key.Recipient().String()})
	env := map[string]string{}
	for _, name := range r.s.d.Env.Names() {
		env[name] = r.s.d.Env.Get(name)
	}
	env["SSL_PATH"], env["NODE_EXTRA_CA_CERTS"] = filepath.Join(r.photos, "SSL"), filepath.Join(r.photos, "client.key")
	r.s.d.Env = config.FromMap(env)
	r.write(filepath.Join(r.photos, "SSL", "server.key"), "secret-tls")
	r.write(filepath.Join(r.photos, "client.key"), "secret-client")
	r.write(filepath.Join(r.photos, "old.enc"), "photo copy")
	r.request(202)
	r.tick()
	files := filesIn(t, r.folder())
	for name, content := range files {
		if strings.Contains(content, "secret-") {
			t.Errorf("%s 看得到憑證的私鑰", name)
		}
	}
	if files["data/photos/old.enc"] != "photo copy" {
		t.Error("照片應該留在外面")
	}
}

// 備份被強制結束、之後又記為失敗時，留下的暫存可能有還沒上鎖的設定，下一次備份要清掉。
func TestResticClearsFinishedStages(t *testing.T) {
	t.Parallel()
	r := newResticSite(t, testdb.New(t), nil)
	r.seed()
	stage := func(id string) string {
		folder := filepath.Join(os.TempDir(), stagePrefix+id)
		r.write(filepath.Join(folder, secretsDir, "deployment.json"), "secret")
		t.Cleanup(func() { _ = os.RemoveAll(folder) })
		return folder
	}
	failed, other := ids.UUID(), ids.UUID()
	testdb.Exec(t, r.s.d.Store, `INSERT INTO restic_backup_runs (id, source, status, requested_at, known_gaps, maintenance_error) VALUES ($1, 'manual', 'failed', 1, 0, false)`, failed)
	mine, theirs := stage(failed), stage(other)
	r.request(202)
	r.tick()
	if _, err := os.Stat(mine); !errors.Is(err, fs.ErrNotExist) {
		t.Error("沒有清掉已經失敗的備份留下的暫存：", err)
	}
	if _, err := os.Stat(theirs); err != nil {
		t.Error("動到了其他網站正在進行的備份：", err)
	}
}
