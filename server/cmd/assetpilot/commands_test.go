package main

import (
	"bytes"
	"crypto/rand"
	"encoding/base64"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func randomKey() string {
	var key [32]byte
	_, _ = rand.Read(key[:])
	return base64.StdEncoding.EncodeToString(key[:])
}

// shell 執行指令，核對結束代碼，並確認輸出沒有任何一把金鑰。
type shell struct {
	t       *testing.T
	secrets []string
}

func newShell(t *testing.T, s *store.Store, env map[string]string) *shell {
	t.Helper()
	sh := &shell{t: t}
	base := map[string]string{"LEGACY_URL": "", "DATABASE_URL": "", "DIRECT_URL": "", "LOG_LEVEL": "", "ENV_PATH": filepath.Join(t.TempDir(), ".env")}
	if s != nil {
		base["DATABASE_URL"] = s.Pool.Config().ConnString()
	}
	for name, value := range env {
		base[name] = value
		if len(value) == 44 { // 只有金鑰是這個長度
			sh.secrets = append(sh.secrets, value)
		}
	}
	for name, value := range base {
		t.Setenv(name, value)
	}
	return sh
}

func (sh *shell) run(code int, args ...string) (stdout, stderr string) {
	sh.t.Helper()
	var out, errs bytes.Buffer
	if got := runCommand(sh.t.Context(), args, &out, &errs); got != code {
		sh.t.Fatalf("%v 的結束代碼是 %d，應為 %d\n%s%s", args, got, code, &out, &errs)
	}
	for _, secret := range sh.secrets {
		if strings.Contains(out.String()+errs.String(), secret) {
			sh.t.Errorf("%v 印出了金鑰", args)
		}
	}
	return out.String(), errs.String()
}

func TestCommandArguments(t *testing.T) {
	sh := newShell(t, nil, nil)
	const id, saved, ready = "--rotation=r", "--confirm-backup", "--confirm-all-instances-ready"
	for _, c := range []struct {
		args []string
		want string
	}{
		{[]string{"rotate:key"}, "dry-run 操作需要 --purpose=<用途>"},
		{[]string{"rotate:key", "--purpose=x"}, "不支援的用途：x"},
		{[]string{"rotate:key", "--purpose"}, "選項 --purpose 缺少值"},
		{[]string{"rotate:key", "--purpose", "--prepare"}, "選項 --purpose 缺少值"},
		{[]string{"rotate:key", "--purpose=jwt", "--purpose=jwt"}, "選項 --purpose 不可重複"},
		{[]string{"rotate:key", "--prepare=1"}, "選項 --prepare 不接受值"},
		{[]string{"rotate:key", "jwt"}, "未知選項：jwt"},
		{[]string{"rotate:key", "--prepare", "--apply", "--purpose=jwt"}, "一次只能指定一種操作"},
		{[]string{"rotate:key", "--prepare", "--purpose", "jwt"}, "prepare 操作前須確認 DB 與對應 Root KEK 備份可復原：--confirm-backup"},
		{[]string{"rotate:key", "--apply", "--purpose=jwt", saved}, "apply 操作需要明確確認所有執行副本都支援 keyring：--confirm-all-instances-ready"},
		{[]string{"rotate:key", "--activate", saved, ready}, "activate 操作需要 --rotation=<id>"},
		{[]string{"rotate:key", "--resume", id, "--purpose=jwt", saved}, "resume 操作請使用 --rotation，不要指定 --purpose"},
		{[]string{"rotate:key", "--rollback", id}, "rollback 操作前須確認 DB 與對應 Root KEK 備份可復原：--confirm-backup"},
		{[]string{"rotate:key", "--purpose=jwt", saved}, "dry-run 不接受備份、副本確認或 rotation id"},
		{[]string{"rotate:key", "--purpose=jwt"}, "請先設定 DATABASE_URL"},
		{[]string{"migrate:export"}, "選項 --output 缺少值"},
		{[]string{"migrate:export", "--output=a", "--key-file=b", "--generate-key"}, "不支援同時指定 --generate-key 與 --key-file"},
		{[]string{"migrate:import", "--output=a"}, "未知選項：--output=a"},
		{[]string{"migrate:import", "--key-file=a"}, "選項 --input 缺少值"},
		{[]string{"migrate:import", "--input=a"}, "缺少搬遷金鑰（ASSETPILOT_MIGRATION_KEY 或 --key-file）"},
		{[]string{"rootkek:openbao"}, "請選擇 --status 或 --rewrap 其中一種操作"},
		{[]string{"rootkek:openbao", "--status", "--rewrap"}, "請選擇 --status 或 --rewrap 其中一種操作"},
		{[]string{"rotate-photo-master-key", "--apply", "yes"}, "未知選項：yes"},
	} {
		if out, got := sh.run(1, c.args...); out != "" || !strings.HasPrefix(got, c.want+"\n\n用法：\n  assetpilot "+c.args[0]) {
			t.Errorf("%v 得到 %q，應為 %q", c.args, got, c.want)
		}
	}
	if _, got := sh.run(2, "rotate"); !strings.Contains(got, "沒有 rotate 這個指令。可以使用：backup:seal、healthcheck、migrate:export、") {
		t.Errorf("得到 %q", got)
	}
}

func TestRotateKeyCommand(t *testing.T) {
	s := testdb.New(t)
	sh := newShell(t, s, map[string]string{"KEYRING_ENABLE": "true", "KEYRING_ROOT_KEK": randomKey(), "PHOTO_MASTER_KEY": randomKey(), "API_TOKEN_ENCRYPTION_KEY": randomKey()})
	active := func() string {
		t.Helper()
		return testdb.One[string](t, s, "SELECT kid FROM keyring_keys WHERE purpose = 'api-token' AND status = 'active'")
	}
	out, _ := sh.run(0, "rotate:key", "--purpose=api-token")
	first := active()
	if out != "用途=api-token；active kid="+first+"\n待重新加密資料列：0\n[dry-run] 未變更資料。\n" {
		t.Errorf("得到 %q", out)
	}
	out, _ = sh.run(0, "rotate:key", "--prepare", "--purpose=api-token", "--confirm-backup")
	found := regexp.MustCompile(`^已建立 pending 輪換；rotation id=(\S+)。尚未切換 active key。\n$`).FindStringSubmatch(out)
	if found == nil || active() != first {
		t.Fatalf("得到 %q", out)
	}
	rotation := "--rotation=" + found[1]
	if _, got := sh.run(1, "rotate:key", "--prepare", "--purpose=api-token", "--confirm-backup"); got != "ROTATION_IN_PROGRESS: 已有 api-token 金鑰輪換工作尚未完成\n" {
		t.Errorf("得到 %q", got)
	}
	out, _ = sh.run(0, "rotate:key", "--activate", rotation, "--confirm-backup", "--confirm-all-instances-ready")
	if !strings.HasPrefix(out, "已啟用輪換 ") || !strings.HasSuffix(out, "狀態=completed；已掃描=0；已重加密=0\n") || active() == first {
		t.Errorf("得到 %q", out)
	}
	if out, _ = sh.run(0, "rotate:key", "--rollback", rotation, "--confirm-backup"); !strings.HasPrefix(out, "已回滾輪換 ") || active() != first {
		t.Errorf("得到 %q", out)
	}
	out, _ = sh.run(0, "rotate:key", "--apply", "--purpose=jwt", "--confirm-backup", "--confirm-all-instances-ready")
	if strings.Count(out, "\n") != 3 || !strings.Contains(out, "狀態=completed") {
		t.Errorf("得到 %q", out)
	}
}

// 從舊環境匯出，匯入到金鑰完全不同的新環境。
func TestMigrateCommands(t *testing.T) {
	from, to := testdb.New(t), testdb.New(t)
	testdb.User(t, from, "u1")
	dir := t.TempDir()
	archive := filepath.Join(dir, "assetpilot.apm")
	keys := func() map[string]string {
		return map[string]string{"KEYRING_ENABLE": "true", "KEYRING_ROOT_KEK": randomKey(), "PHOTO_MASTER_KEY": randomKey(), "API_TOKEN_ENCRYPTION_KEY": randomKey()}
	}
	old := newShell(t, from, keys())
	out, _ := old.run(0, "migrate:export", "--output="+archive, "--generate-key")
	if !strings.HasPrefix(out, "已建立搬遷包："+archive+"\n照片金鑰=0；Webhook secret=0；SQL bytes=") || !strings.Contains(out, "搬遷金鑰已寫入："+archive+".key") {
		t.Errorf("得到 %q", out)
	}
	for _, path := range []string{archive, archive + ".key"} {
		if info, err := os.Stat(path); err != nil || info.Mode().Perm() != 0o600 {
			t.Errorf("%s 的權限是 %v %v", path, info.Mode(), err)
		}
	}
	if _, got := old.run(1, "migrate:export", "--output="+archive, "--generate-key"); !strings.HasPrefix(got, "不支援覆寫既有檔案："+archive+"\n") {
		t.Errorf("得到 %q", got)
	}
	// 只有金鑰檔已經存在時，不能留下剛建立的搬遷包。
	other := filepath.Join(dir, "other.apm")
	if err := os.WriteFile(other+".key", []byte("別人的"), 0o600); err != nil {
		t.Fatal(err)
	}
	old.run(1, "migrate:export", "--output="+other, "--generate-key")
	if _, err := os.Stat(other); !os.IsNotExist(err) {
		t.Error("失敗後留下了不完整的搬遷包")
	}

	env := keys()
	env["ASSETPILOT_MIGRATION_BACKUP_DIR"] = filepath.Join(dir, "backups")
	env["ASSETPILOT_MIGRATION_KEY"] = randomKey()
	fresh := newShell(t, to, env)
	if _, got := fresh.run(1, "migrate:import", "--input="+archive); !strings.HasPrefix(got, "搬遷匯入失敗：") {
		t.Errorf("金鑰錯誤時得到 %q", got)
	}
	out, _ = fresh.run(0, "migrate:import", "--input", archive, "--key-file", archive+".key")
	if !strings.HasPrefix(out, "搬遷匯入完成，已使用新 keyring 重新加密並驗證。\n") {
		t.Errorf("得到 %q", out)
	}
	if n := testdb.One[int](t, to, "SELECT count(*) FROM users WHERE id = 'u1'"); n != 1 {
		t.Error("使用者沒有搬過來")
	}
	if saved, _ := os.ReadDir(env["ASSETPILOT_MIGRATION_BACKUP_DIR"]); len(saved) != 1 {
		t.Errorf("匯入前的副本有 %d 份", len(saved))
	}
	if out, _ := fresh.run(0, "rotate:key", "--purpose=photo"); !strings.Contains(out, "待重新加密資料列：0") {
		t.Errorf("匯入後金鑰環不能使用：%q", out)
	}
}

func TestRootKEKCommand(t *testing.T) {
	sh := newShell(t, testdb.New(t), map[string]string{"KEYRING_ENABLE": "true", "KEYRING_ROOT_KEK": randomKey()})
	if out, _ := sh.run(0, "rootkek:openbao", "--status"); out != "Root KEK provider = env\n目前使用 env 供應者；KEYRING_ROOT_KEK 直接由部署環境變數提供。\n" {
		t.Errorf("得到 %q", out)
	}
	if _, got := sh.run(1, "rootkek:openbao", "--rewrap"); got != "RootKekProviderError: KEYRING_ROOT_KEK_PROVIDER 不是 openbao；沒有需要 rewrap 的資料\n" {
		t.Errorf("得到 %q", got)
	}
}

func TestMasterKeyCommand(t *testing.T) {
	s := testdb.New(t)
	keys := map[string]string{"PHOTO_MASTER_KEY_OLD": randomKey(), "PHOTO_MASTER_KEY": randomKey()}
	raw := func(name string) []byte { b, _ := base64.StdEncoding.DecodeString(keys[name]); return b }
	deks := map[string][]byte{"u1": keyring.NewDEK(), "u2": keyring.NewDEK()}
	for user, name := range map[string]string{"u1": "PHOTO_MASTER_KEY_OLD", "u2": "PHOTO_MASTER_KEY"} { // u2 上次已經換過
		testdb.User(t, s, user)
		w, err := keyring.WrapDEK(raw(name), deks[user])
		if err != nil {
			t.Fatal(err)
		}
		testdb.Exec(t, s, "INSERT INTO user_photo_keys (user_id, wrapped_dek, iv, tag, created_at) VALUES ($1, $2, $3, $4, 1)", user, w.Wrapped, w.IV, w.Tag)
	}
	opened := func(name, user string) bool {
		t.Helper()
		var w keyring.WrappedDEK
		if err := s.Pool.QueryRow(t.Context(), "SELECT wrapped_dek, iv, tag FROM user_photo_keys WHERE user_id = $1", user).Scan(&w.Wrapped, &w.IV, &w.Tag); err != nil {
			t.Fatal(err)
		}
		dek, err := keyring.UnwrapDEK(raw(name), w)
		return err == nil && bytes.Equal(dek, deks[user])
	}
	sh := newShell(t, s, keys)
	const scanned = "掃描 user_photo_keys：2 列\n待輪替：1 列；已是新金鑰、略過：1 列\n"
	if out, _ := sh.run(0, "rotate-photo-master-key"); !strings.HasPrefix(out, scanned+"[dry-run]") || !opened("PHOTO_MASTER_KEY_OLD", "u1") {
		t.Errorf("得到 %q", out)
	}
	if out, _ := sh.run(0, "rotate-photo-master-key", "--apply"); !strings.HasPrefix(out, scanned+"已完成輪替：1 列") || !opened("PHOTO_MASTER_KEY", "u1") || !opened("PHOTO_MASTER_KEY", "u2") {
		t.Errorf("得到 %q", out)
	}
	if out, _ := sh.run(0, "rotate-photo-master-key", "--apply"); !strings.HasSuffix(out, "沒有需要輪替的列，結束。\n") {
		t.Errorf("重跑得到 %q", out)
	}

	wrongKeys := newShell(t, s, map[string]string{"PHOTO_MASTER_KEY_OLD": randomKey(), "PHOTO_MASTER_KEY": randomKey()})
	if _, got := wrongKeys.run(1, "rotate-photo-master-key", "--apply"); !strings.HasPrefix(got, "有 2 列無法用舊或新金鑰解開，已中止") || !opened("PHOTO_MASTER_KEY", "u1") {
		t.Errorf("得到 %q", got)
	}
	testdb.Exec(t, s, "UPDATE keyring_control SET enabled = 1")
	if _, got := wrongKeys.run(1, "rotate-photo-master-key"); !strings.HasPrefix(got, "金鑰環已啟用") {
		t.Errorf("得到 %q", got)
	}
	missing := newShell(t, s, map[string]string{"PHOTO_MASTER_KEY_OLD": "", "PHOTO_MASTER_KEY": randomKey()})
	if _, got := missing.run(1, "rotate-photo-master-key"); got != "未設定 PHOTO_MASTER_KEY_OLD\n" {
		t.Errorf("得到 %q", got)
	}
}
