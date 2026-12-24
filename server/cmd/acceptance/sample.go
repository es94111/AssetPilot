package main

import (
	"crypto/hmac"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"flag"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"time"

	"github.com/es94111/AssetPilot/server/db"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/store"
)

// 產生一份像真實使用好幾年的合成資料，格式和正式環境的備份相同：
//
//	5.1.0 建立並使用 ─▶ 6.0.0 升級、加密照片 ─▶ 目前的 v6 升級、啟用金鑰環 ─▶ 匯出 .apb 與 pg_dump
//
// 資料庫結構另外改成 db/schema.upgraded 記錄的舊版樣子，那是更早以前建立的網站才有的差異。
const (
	image510 = "es94111/assetpilot@sha256:1c7c523be81f20b5fa3ee119ad277f4a2d49cef39358eb69b9404aed0f3e7974"
	image600 = "es94111/assetpilot@sha256:da79f3e730d1c616f8877b767f91ca12bfb8402e216a3edf1858881b34e1891c"
)

// sampleSite 是合成網站平常的網址。建立資料時用測試網址登入，驗收時改用這個。
const sampleSite = "https://assetpilot.sample.test"

func sampleMain(args []string) int {
	set := flag.NewFlagSet("sample", flag.ExitOnError)
	out := set.String("out", "", "輸出的資料夾，必須是空的或不存在")
	v6 := set.String("v6", v6Image, "目前的 v6 映像")
	ring := set.Bool("keyring", true, "升級後啟用金鑰環。沒有啟用時，照片與 Webhook 直接用設定檔的金鑰加密")
	_ = set.Parse(args)
	if *out == "" {
		set.Usage()
		return 2
	}
	ctx, stop := interruptible()
	defer stop()
	l := &lab{ctx: ctx, options: options{v6: *v6}, name: "sample"}
	return exitCode(l.do(func(l *lab) { l.sample(*out, *ring) }))
}

func (l *lab) sample(out string, ring bool) {
	l.must(os.MkdirAll(out, 0o700), "建立輸出資料夾")
	entries, err := os.ReadDir(out)
	l.check(err == nil && len(entries) == 0, "輸出的資料夾不是空的")
	secret := func() string { return base64.StdEncoding.EncodeToString([]byte(random(16))) }
	public, private, err := config.NewVAPIDKeys()
	l.must(err, "產生推播金鑰")
	env := map[string]string{
		"JWT_SECRET": random(32), "API_TOKEN_ENCRYPTION_KEY": random(32), "PHOTO_MASTER_KEY": secret(), "NOTIFICATION_AI_SETTINGS_KEY": random(32),
		"INVOS_CONNECTION_ENCRYPTION_KEY": secret(), "VAPID_PUBLIC_KEY": public, "VAPID_PRIVATE_KEY": private,
	}
	pg := l.postgres("postgres", postgres17)
	data, uploads := l.volume("data"), l.volume("uploads")
	mounts := []string{"--volume", data + ":/app/data", "--volume", uploads + ":/app/uploads"}
	// 舊版映像沒有準備照片資料夾的權限。
	l.docker("run", "--rm", "--network", "none", "--volume", data+":/data", "--volume", uploads+":/uploads", "--entrypoint", "chown", postgres17, "1001:1001", "/data", "/uploads")
	version := func(name, image string) *app {
		args := mounts
		for key, value := range env { // 全部是這一次產生的測試金鑰
			args = append(args, "--env", key+"="+value)
		}
		a := l.startApp(name, image, pg, args...)
		a.waitHealthy(2 * time.Minute)
		return a
	}

	first := version("app-510", image510)
	key := first.setup()
	first.login(key)
	first.stop()
	l.ageSchema(pg)
	l.fill(pg)
	l.say("5.1.0：建立 %d 位使用者、%s 筆交易", len(sampleUsers), pg.query("assetpilot", "SELECT count(*) FROM transactions"))

	second := version("app-600", image600)
	second.cookie = first.cookie
	second.waitReady(2 * time.Minute)
	l.use(second, "舊")
	second.stop()

	if ring {
		env["KEYRING_ROOT_KEK"], env["KEYRING_ENABLE"] = secret(), "true"
	}
	l.connect(pg, env, false) // 啟用金鑰環以前建立的 Webhook
	third := version("app-v6", l.v6)
	third.cookie = second.cookie
	third.waitReady(2 * time.Minute)
	l.use(third, "新")
	l.connect(pg, env, true)
	third.login(key) // 用真正的登入流程留下一個有效的登入
	l.say("升級到目前的 v6，資料庫 %s", pg.query("assetpilot", "SELECT pg_size_pretty(pg_database_size('assetpilot'))"))

	// 其中一張照片當作存在 S3，檔案只出現在 Restic 快照。
	remote := pg.query("assetpilot", "SELECT id || '|' || local_path FROM transaction_attachments ORDER BY created_at DESC LIMIT 1")
	remoteID, remotePath, _ := strings.Cut(remote, "|")
	pg.query("assetpilot", "UPDATE transaction_attachments SET storage = 's3', bucket = 'sample-photos', object_key = 'sample-key', local_path = '' WHERE id = '"+remoteID+"'")

	phrase := "sample-" + random(12)
	body, err := json.Marshal(fields{"passphrase": phrase})
	l.must(err, "產生請求")
	status, archive, _, err := third.send("POST", "/api/database/export", "application/json", strings.NewReader(string(body)))
	l.must(err, "匯出備份")
	l.check(status == 200, "匯出備份得到 %d", status)
	third.stop()
	var keys strings.Builder
	keys.WriteString("# 合成資料的測試金鑰\n")
	for name, value := range env {
		fmt.Fprintf(&keys, "%s=%s\n", name, value)
	}
	keys.WriteString("APP_URL=" + sampleSite + "\nSMTP_HOST=smtp.example.com\nSMTP_USER=sample\nSMTP_PASSWORD=\"sample-password\"\nSENTRY_DSN=https://sample@sentry.example.com/1\nRESEND_API_KEY=sample-resend\n" +
		"TRANSACTION_PHOTO_S3_BUCKET=sample-photos\nTRANSACTION_PHOTO_S3_ACCESS_KEY_ID=sample-access\nTRANSACTION_PHOTO_S3_SECRET_ACCESS_KEY=sample-secret-key\n")
	write := func(name string, content []byte) {
		l.must(os.WriteFile(filepath.Join(out, name), content, 0o600), "寫入 "+name)
	}
	write("backup.apb", archive)
	write("passphrase.txt", []byte(phrase+"\n"))
	write("keys.env", []byte(keys.String()))
	dump, err := exec.CommandContext(l.ctx, "docker", "exec", pg.name, "pg_dump", "-U", "assetpilot", "-Fc", "assetpilot").Output()
	l.must(err, "pg_dump")
	write("backup.dump", dump)
	l.docker("cp", third.name+":/app/uploads/transaction-photos", filepath.Join(out, "photos"))
	l.snapshotFolder(pg, out, dump, remoteID, remotePath)
	l.must(os.Remove(filepath.Join(out, "photos", remotePath)), "移走 S3 的照片")
	l.say("已寫入 %s：backup.apb（%d KB）、backup.dump、passphrase.txt、keys.env、photos", out, len(archive)>>10)
}

// snapshotFolder 產生 restic restore 之後的資料夾，格式和 internal/backup 的 capture 相同。
func (l *lab) snapshotFolder(pg *database, out string, dump []byte, remoteID, remotePath string) {
	dir := filepath.Join(out, "snapshot", "tmp", "assetpilot-restic-sample")
	l.must(os.MkdirAll(filepath.Join(dir, "attachments"), 0o700), "建立快照")
	type attachment struct {
		ID        string `json:"id"`
		Storage   string `json:"storage"`
		LocalPath string `json:"localPath"`
		File      string `json:"file"`
		SHA256    string `json:"sha256"`
	}
	var list []attachment
	for line := range strings.Lines(pg.query("assetpilot", "SELECT id || '|' || storage || '|' || coalesce(local_path, '') FROM transaction_attachments")) {
		f := strings.Split(strings.TrimSpace(line), "|")
		from := f[2]
		if f[0] == remoteID {
			from = remotePath
		}
		b := l.read(filepath.Join(out, "photos", from))
		file := filepath.Join("attachments", f[0])
		l.must(os.WriteFile(filepath.Join(dir, file), b, 0o600), "寫入快照")
		list = append(list, attachment{f[0], f[1], f[2], file, sum(b)})
	}
	b, err := json.Marshal(fields{"database": fields{"file": "database.dump", "sha256": sum(dump)}, "attachments": list})
	l.must(err, "產生 manifest.json")
	l.must(os.WriteFile(filepath.Join(dir, "manifest.json"), b, 0o600), "寫入快照")
	l.must(os.WriteFile(filepath.Join(dir, "database.dump"), dump, 0o600), "寫入快照")
}

// ageSchema 把結構改成從更早的版本升級上來的樣子，和 internal/backup 測試的同名函式做相同的事。
func (l *lab) ageSchema(pg *database) {
	var sql strings.Builder
	for line := range strings.Lines(db.Upgraded) {
		if strings.HasPrefix(line, "#") {
			continue
		}
		f := strings.Split(strings.TrimSuffix(line, "\n"), "\t")
		table, name, _ := strings.Cut(f[1], ".")
		alter, definition := "ALTER TABLE "+table, f[2]
		if f[0] == "constraint" {
			fmt.Fprintf(&sql, "%s DROP CONSTRAINT IF EXISTS %s;\n", alter, name)
			if definition != "-" {
				fmt.Fprintf(&sql, "%s ADD CONSTRAINT %s %s;\n", alter, name, definition)
			}
			continue
		}
		alter += " ALTER COLUMN " + name
		if _, value, found := strings.Cut(definition, " DEFAULT "); found {
			fmt.Fprintf(&sql, "%s SET DEFAULT %s;\n", alter, value)
		} else {
			fmt.Fprintf(&sql, "%s DROP DEFAULT;\n", alter)
		}
		if !strings.Contains(definition, "NOT NULL") {
			fmt.Fprintf(&sql, "%s DROP NOT NULL;\n", alter)
		}
	}
	pg.query("assetpilot", sql.String())
}

// use 透過 API 使用需要加密或計算的功能。
func (l *lab) use(a *app, name string) {
	picture := photo(120)
	for i := range 2 {
		tx := a.addTransaction(fmt.Sprintf("%s版的照片 %d", name, i+1))
		a.checkPhoto(a.upload(tx, picture), picture)
	}
	today := time.Now().UTC().Add(8 * time.Hour).Format(time.DateOnly)
	a.api("POST", "/api/user/api-tokens", 201, fields{"name": name + "版的自動化", "scopes": []string{"transactions:read", "accounts:read"}})
	a.api("POST", "/api/user/mcp-credentials", 201, fields{"name": name + "版的 AI 工具"})
	a.api("POST", "/api/transfers", 201, fields{"fromAccountId": "a1-2", "toAccountId": "a1-1", "amount": 5000, "date": today, "note": name})
	a.api("POST", "/api/accounts/credit-card-repayment", 200, fields{"fromAccountId": "a1-2", "date": today, "totalAmount": 3000})
}

// connect 放入要由外部服務建立的連線：Webhook、AI 服務、發票存摺與 AI 工具的授權。
func (l *lab) connect(pg *database, env map[string]string, upgraded bool) {
	s, err := store.Open(l.ctx, "postgresql://assetpilot:"+l.password+"@"+pg.ip+":5432/assetpilot", 2)
	l.must(err, "連到資料庫")
	defer s.Pool.Close()
	run := func(sql string, args ...any) {
		_, err := s.Pool.Exec(l.ctx, sql, args...)
		l.must(err, "放入連線")
	}
	seal := func(plain, key string) string {
		text, err := keyring.EncryptSecret(plain, key)
		l.must(err, "加密")
		return text
	}
	now := time.Now().UnixMilli()
	for i := range map[bool]int{false: 3}[upgraded] {
		plain, id := "whsec_"+random(20), fmt.Sprintf("wh-%d", i+1)
		run(`INSERT INTO webhook_subscriptions (id, user_id, url, secret_encrypted, secret_prefix, events, active, created_at, updated_at)
			VALUES ($1, 'sample-2', 'https://hooks.example.com/sample', $2, $3, 'transaction.created', 1, $4, $4)`, id, seal(plain, env["API_TOKEN_ENCRYPTION_KEY"]), plain[:14], now)
		run(`INSERT INTO webhook_deliveries (id, subscription_id, user_id, event_type, payload, status, created_at, updated_at)
			VALUES ('wd-' || $1::text, $1, 'sample-2', 'transaction.created', '{}', 'pending', $2, $2)`, id, now)
	}
	if !upgraded {
		return
	}
	run("INSERT INTO account_recovery_codes (id, user_id, code_hash, hash_version, created_at) VALUES ('rc-1', 'sample-3', 'sample', 2, $1)", now)
	run("INSERT INTO notification_ai_settings (id, endpoint, model, key_encrypted, enabled, revision) VALUES (1, 'https://ai.example.com/v1', 'sample', $1, 1, 'r1')",
		seal("sk-sample", strings.ToLower(env["NOTIFICATION_AI_SETTINGS_KEY"])))
	master, err := base64.StdEncoding.DecodeString(env["INVOS_CONNECTION_ENCRYPTION_KEY"])
	l.must(err, "發票金鑰")
	mac := hmac.New(sha256.New, master)
	mac.Write([]byte("assetpilot:invos-connection:v1:sample-2"))
	run("INSERT INTO invos_connections (user_id, token_ciphertext, revision) VALUES ('sample-2', $1, 'r1')", seal("sample-token", hex.EncodeToString(mac.Sum(nil))))
	run(`INSERT INTO mcp_oauth_clients (client_id, client_id_issued_at, redirect_uris, client_name, client_secret_hash, token_endpoint_auth_method, created_at)
		VALUES ('client-1', 1, '["https://ai.example.com/callback"]', '合成 AI', $1, 'client_secret_post', $2)`, auth.HashToken("sample"), now)
	for _, kind := range []string{"access", "refresh"} {
		run(`INSERT INTO mcp_oauth_tokens (token_hash, token_type, family_id, user_id, client_id, client_name, resource, scope, issued_at, expires_at)
			VALUES ($1, $2, 'f1', 'sample-3', 'client-1', '合成 AI', $3, 'mcp:read', $4, $5)`, auth.HashToken(random(8)), kind, sampleSite+"/api/mcp", now, now+30*24*3600*1000)
	}
}
