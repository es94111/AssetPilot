package main

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"maps"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"time"

	"github.com/es94111/AssetPilot/server/internal/backup"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/recurring"
)

// kept 是會帶進隔離環境的設定：解密金鑰、登入效期與網址。
// 其他一律不帶，寄信、推播服務、第三方登入、備份桶、錯誤回報與外部報價都因此沒有設定。
var kept = regexp.MustCompile(`^(JWT_SECRET|JWT_EXPIRES|APP_JWT_EXPIRES|SESSION_IDLE_TIMEOUT_DAYS|TRUST_PROXY|APP_URL|API_TOKEN_ENCRYPTION_KEY|RECOVERY_CODE_LEGACY_PEPPER|` +
	`NOTIFICATION_AI_SETTINGS_KEY|INVOS_CONNECTION_ENCRYPTION_KEY|PHOTO_MASTER_KEY(_OLD)?|KEYRING_ROOT_KEK|KEYRING_ROOT_KEK_PROVIDER|KEYRING_ENABLE|VAPID_PUBLIC_KEY|VAPID_PRIVATE_KEY|VAPID_SUBJECT)$`)

func (r *copyRun) readKeys() {
	b, err := os.ReadFile(r.keys)
	r.check(err == nil, "讀不到金鑰設定檔")
	r.values = parseKeys(string(b))
	// 「# env 名稱…」列出正式環境有設定、但沒有交出內容的變數。
	for line := range strings.Lines(string(b)) {
		if names, ok := strings.CutPrefix(line, "# env "); ok {
			r.named = append(r.named, strings.Fields(names)...)
		}
	}
	inside := map[string]string{}
	var dropped []string
	for name, value := range r.values {
		switch {
		case value == "":
		case kept.MatchString(name):
			inside[name] = value
		default:
			dropped = append(dropped, name)
		}
	}
	for _, name := range []string{"JWT_SECRET", "API_TOKEN_ENCRYPTION_KEY"} {
		r.check(inside[name] != "", "金鑰設定檔沒有 %s。它可能在 /app/data/.env，不在部署平台的環境變數", name)
	}
	r.check(inside["KEYRING_ROOT_KEK_PROVIDER"] != "openbao", "正式環境的根金鑰由 OpenBao 保管，隔離環境連不到。請先告訴處理的人，需要另外準備")
	r.origin = origin
	if u := strings.TrimRight(inside["APP_URL"], "/"); u != "" {
		r.origin = u
	}
	r.env = config.FromMap(inside)
	slices.Sort(dropped)
	if len(dropped) > 0 {
		r.report.note("沒有帶進隔離環境的設定（%d 項）：%s", len(dropped), strings.Join(dropped, "、"))
	}
}

// parseKeys 讀取 名稱=值，接受 export 開頭與成對的引號。
func parseKeys(text string) map[string]string {
	values := map[string]string{}
	for line := range strings.Lines(strings.TrimPrefix(text, "\ufeff")) {
		line = strings.TrimPrefix(strings.TrimSpace(line), "export ")
		name, value, ok := strings.Cut(line, "=")
		if !ok || strings.HasPrefix(line, "#") {
			continue
		}
		value = strings.TrimSpace(value)
		if n := len(value); n >= 2 && value[0] == value[n-1] && strings.ContainsRune("\"'`", rune(value[0])) {
			value = value[1 : n-1]
		}
		values[strings.TrimSpace(name)] = value
	}
	return values
}

// checkIsolation 在放入任何資料以前，先證明這個網路連不出去。
func (r *copyRun) checkIsolation() {
	r.check(r.open || r.docker("network", "inspect", "--format", "{{.Internal}}", r.network) == "true", "網路沒有設成內部網路")
	r.pgImage = r.postgresImage()
	r.pg = r.memoryPostgres("postgres", r.pgImage)
	r.probe(r.network)
	r.report.pass("隔離", "開始前確認過：連不到外部網址、查不到外部網域，也沒有對外的路由")
}

// memoryPostgres 的資料只放在記憶體，不寫到磁碟。
func (r *copyRun) memoryPostgres(alias, image string) *database {
	c := r.lab.run(alias, image, []string{
		"--network-alias", alias, "--env", "POSTGRES_DB=" + dbOld, "--env", "POSTGRES_USER=assetpilot", "--env", "POSTGRES_PASSWORD=" + r.password,
		"--env", "PGDATA=/memory/data", "--tmpfs", "/memory:rw,mode=1777", "--shm-size", "256m",
	}, "postgres", "-c", "fsync=off", "-c", "synchronous_commit=off", "-c", "full_page_writes=off", "-c", "log_min_messages=fatal", "-c", "log_min_error_statement=panic")
	db := &database{c, alias}
	db.wait()
	return db
}

// probe 從指定的網路試著對外連線。連得到資料庫、連不到外面，才算隔離成功；
// 兩個都連不到代表檢查本身壞了，不能當成通過。
func (r *copyRun) probe(network string) {
	script := `nc -z -w 5 ` + r.pg.ip + ` 5432 || { echo inside; exit 0; }
ip route | grep -q '^default' && echo route
for target in "1.1.1.1 443" "8.8.8.8 53" "142.250.0.1 443" "1.1.1.1 25" "1.1.1.1 587"; do nc -z -w 2 $target 2>/dev/null && echo "$target"; done
for name in openapi.twse.com.tw api.resend.com fcm.googleapis.com; do nslookup -timeout=2 "$name" 2>/dev/null | grep -A9 '^Name:' | grep -q '^Address' && echo "$name"; done
true`
	out := r.docker("run", "--rm", "--network", network, "--entrypoint", "sh", postgres17, "-c", script)
	r.check(out != "inside", "隔離檢查本身失敗：連不到自己的資料庫")
	r.check(out == "", "這個環境可以對外連線（%s），已停止，沒有啟動任何 AssetPilot", strings.Join(strings.Fields(out), " "))
}

func (r *copyRun) restoreBackup() {
	info, err := os.Stat(r.backup)
	r.check(err == nil, "找不到備份檔")
	file := r.backup
	if info.IsDir() {
		file = r.openSnapshot()
	}
	f, err := os.Open(file)
	r.check(err == nil, "打不開備份檔")
	defer func() { _ = f.Close() }()
	head := make([]byte, 5)
	_, err = io.ReadFull(f, head)
	r.check(err == nil, "備份檔是空的")
	_, err = f.Seek(0, io.SeekStart)
	r.must(err, "讀取備份檔")
	// 其他平台匯出的檔案可能提到這些角色，先建立同名的空角色，不能登入。
	for _, role := range []string{"postgres", "anon", "authenticated", "service_role"} {
		r.pg.query(dbOld, "CREATE ROLE "+role+" NOLOGIN")
	}
	switch {
	case bytes.HasPrefix(head, []byte("APB")):
		r.backupKind = "AssetPilot 加密備份（.apb）"
		r.restoreArchive(f, func() int64 { info, err := f.Stat(); r.must(err, "讀取備份檔"); return info.Size() }())
	case string(head) == "PGDMP":
		r.backupKind = "pg_dump 自訂格式"
		r.restoreDump(file)
	default:
		r.backupKind = "pg_dump 文字格式"
		r.feed(f)
	}
	tables := r.pg.query(dbOld, "SELECT count(*) FROM pg_tables WHERE schemaname = 'public'")
	rows := r.pg.query(dbOld, "SELECT (SELECT count(*) FROM users) || ' 位使用者、' || (SELECT count(*) FROM transactions) || ' 筆交易'")
	r.check(r.pg.query(dbOld, "SELECT count(*) > 0 FROM users") == "t", "備份裡沒有任何使用者")
	r.report.pass("還原", fmt.Sprintf("%s，還原出 %s 張資料表、%s", r.backupKind, tables, rows))
}

func (r *copyRun) restoreArchive(f *os.File, size int64) {
	r.check(r.passphraseFile != "", "這是加密備份，請用 -passphrase-file 指定只有一行密語的檔案")
	b, err := os.ReadFile(r.passphraseFile)
	r.check(err == nil, "讀不到備份密語的檔案")
	source, err := backup.OpenArchive(f, size, strings.TrimRight(strings.TrimPrefix(string(b), "\ufeff"), "\r\n"))
	r.check(!errors.Is(err, backup.ErrDecryption), "備份密語不對，或檔案已經損壞")
	r.check(err == nil, "不是有效的 AssetPilot 備份檔")
	sql, err := source()
	r.must(err, "解開備份檔")
	defer func() { _ = sql.Close() }()
	r.feed(sql) // 解開的內容直接送進資料庫，不寫到磁碟
}

// feed 把 SQL 送進資料庫，任何一句失敗就停止。
func (r *copyRun) feed(sql io.Reader) {
	cmd := exec.CommandContext(r.ctx, "docker", "exec", "--interactive", r.pg.name,
		"psql", "-X", "-q", "-v", "ON_ERROR_STOP=1", "-v", "VERBOSITY=sqlstate", "-U", "assetpilot", "-d", dbOld)
	var errs bytes.Buffer
	cmd.Stdin, cmd.Stderr = sql, &errs
	if err := cmd.Run(); err != nil {
		r.fail("還原失敗：%s", r.visible(errs.String()))
	}
}

// restoreDump 用映像裡的 pg_restore。只還原 public，AssetPilot 的資料都在裡面。
func (r *copyRun) restoreDump(file string) {
	file, err := filepath.Abs(file)
	r.must(err, "備份檔的位置")
	run := func(args ...string) string {
		return r.docker(append([]string{"run", "--rm", "--network", r.network, "--platform", r.platform, "--volume", file + ":/restore.dump:ro", "--user", "0:0",
			"--env", "PGHOST=" + r.pg.ip, "--env", "PGUSER=assetpilot", "--env", "PGPASSWORD=" + r.password, "--entrypoint", "pg_restore-19", r.image}, args...)...)
	}
	version := regexp.MustCompile(`Dumped from database version: (\d+)`).FindStringSubmatch(run("--list", "/restore.dump"))
	r.check(version != nil, "備份檔沒有寫明資料庫版本")
	if version[1] == "19" && r.pgImage != postgres19 {
		// 新版匯出的內容舊版不一定認得。
		r.pg.remove()
		r.pgImage = postgres19
		r.pg = r.memoryPostgres("postgres19", postgres19)
		for _, role := range []string{"postgres", "anon", "authenticated", "service_role"} {
			r.pg.query(dbOld, "CREATE ROLE "+role+" NOLOGIN")
		}
	}
	run("--dbname", dbOld, "--schema", "public", "--no-owner", "--no-privileges", "--exit-on-error", "--single-transaction", "/restore.dump")
}

// openSnapshot 讀取 restic restore 還原出來的資料夾，核對每個檔案的雜湊。
func (r *copyRun) openSnapshot() string {
	found := []string{filepath.Join(r.backup, "manifest.json")}
	if _, err := os.Stat(found[0]); err != nil {
		found, _ = filepath.Glob(filepath.Join(r.backup, "tmp", "assetpilot-restic-*", "manifest.json"))
	}
	r.check(len(found) == 1, "資料夾裡找不到 manifest.json。請指定 restic restore 的目的地")
	r.backup = filepath.Dir(found[0])
	r.snapshot = &manifest{}
	r.check(json.Unmarshal(r.read(found[0]), r.snapshot) == nil, "manifest.json 的格式不對")
	dump := filepath.Join(r.backup, r.snapshot.Database.File)
	r.check(filepath.IsLocal(r.snapshot.Database.File) && sum(r.read(dump)) == r.snapshot.Database.SHA256, "database.dump 的雜湊不符")
	return dump
}

// quietRule 把符合 where 的資料列改成 set，set 是空的就刪除。
type quietRule struct{ table, set, where string }

func (q quietRule) sql() string {
	if q.set == "" {
		return "DELETE FROM " + q.table + " WHERE " + q.where
	}
	return "UPDATE " + q.table + " SET " + q.set + " WHERE " + q.where
}

// quiet 關掉每一種自動工作。網路本來就連不出去，這一步讓兩邊的資料在比較期間不會自己改變。
var quiet = []quietRule{
	{"webhook_deliveries", "next_retry_at = 9007199254740991", "status = 'pending'"},
	{"web_push_subscriptions", "disabled_at = 1", "coalesce(disabled_at, 0) = 0"},
	{"push_devices", "", "true"}, // 停用的手機會在啟動時被清掉，看起來像資料自己改變，所以直接刪除
	{"report_schedules", "enabled = 0", "enabled <> 0"},
	{"line_expense_reminders", "enabled = 0", "enabled <> 0"},
	{"system_settings", "report_schedule_freq = 'off'", "report_schedule_freq <> 'off'"},
	{"system_settings", "stock_auto_update_enabled = 0", "stock_auto_update_enabled <> 0"},
	{"system_settings", "audit_log_retention_days = 'forever'", "audit_log_retention_days <> 'forever'"},
	{"system_settings", "admin_ip_allowlist = ''", "admin_ip_allowlist <> ''"},
	{"restic_backup_settings", "enabled = false", "enabled"},
	{"restic_backup_runs", "status = 'failed', error_code = 'copy'", "status IN ('queued', 'running')"},
	{"keyring_rotation_schedules", "enabled = 0", "enabled <> 0"},
	{"expense_invoices", "retry_match_at = NULL", "retry_match_at IS NOT NULL"},
	{"exchange_rate_settings", "auto_update = 0", "auto_update <> 0"}, // 讀取匯率時會順便更新
}

func (r *copyRun) quieten() {
	changed := 0
	for _, q := range quiet {
		has := fmt.Sprintf("SELECT count(*) FROM information_schema.columns WHERE table_schema = 'public' AND table_name = '%s'", q.table)
		if column, _, ok := strings.Cut(q.set, " = "); ok {
			has += fmt.Sprintf(" AND column_name = '%s'", column)
		}
		if r.pg.query(dbOld, has) == "0" {
			continue // 較舊的結構還沒有這個功能，v6 升級之後會再做一次
		}
		var n int
		_, _ = fmt.Sscan(r.pg.query(dbOld, "WITH x AS ("+q.sql()+" RETURNING 1) SELECT count(*) FROM x"), &n)
		changed += n
	}
	for _, table := range []string{"recurring", "stock_recurring"} {
		if r.pg.query(dbOld, "SELECT to_regclass('public."+table+"') IS NOT NULL") == "t" {
			changed += r.settleRecurring(table)
		}
	}
	r.step("關閉或延後 %d 筆排程", changed)
}

// settleRecurring 把已到期的固定收支與定期定額記為「已處理」，日期照原本的週期往後推，才不會在比較時入帳。
// 期限算到兩天後，比較途中跨過午夜也一樣。
func (r *copyRun) settleRecurring(table string) int {
	until := time.Now().UTC().Add(38 * time.Hour).Format(time.DateOnly)
	n := 0
	rows := r.pg.query(dbOld, "SELECT id || '|' || frequency || '|' || coalesce(last_generated, '') || '|' || coalesce(start_date, '') FROM "+table+" WHERE is_active = 1")
	for line := range strings.Lines(rows) {
		f := strings.Split(strings.TrimSpace(line), "|")
		if len(f) != 4 {
			continue
		}
		// v6 過了 2 月會把 31 日變成 28 日，v7 回到月底。取比較早的那一天，兩邊才都不會入帳。
		after := func(day string) string {
			v7, v6 := recurring.NextDate(day, f[1], f[3]), recurring.NextDate(day, f[1], "")
			if v7 == "" || v6 != "" && v6 < v7 {
				return v6
			}
			return v7
		}
		last, next := "", f[3]
		if f[2] != "" {
			last, next = f[2], after(f[2])
		}
		for next != "" && next <= until {
			last, next = next, after(next)
		}
		if last != "" && last != f[2] {
			r.pg.query(dbOld, fmt.Sprintf("UPDATE %s SET last_generated = '%s' WHERE id = '%s'", table, last, strings.ReplaceAll(f[0], "'", "''")))
			n++
		}
	}
	return n
}

// upgrade 用 v6 把副本升級到最後的結構，並確認資料沒有減少。
func (r *copyRun) upgrade() {
	r.checkStuckPlans()
	r.quieten()
	before := r.pg.contents(dbOld)
	s := r.startSite("app-upgrade", r.v6, dbOld, nil)
	s.waitHealthy(3 * time.Minute)
	r.eventually(2*time.Minute, "v6 完成資料庫升級", func() bool {
		r.check(s.running(), "v6 自己停止了，可能是金鑰設定檔和資料庫不相符")
		return s.status("/api/setup/status") == 200 && r.pg.query(dbOld, "SELECT to_regclass('public.keyring_rotation_settings') IS NOT NULL") == "t"
	})
	time.Sleep(3 * time.Second) // 啟動時的工作在開始回應之後才做
	s.stop()
	r.quieten()
	after := r.pg.contents(dbOld)
	var changed []string
	for _, table := range slices.Sorted(maps.Keys(before)) {
		if before[table] == after[table] || slices.Contains(startupTables, table) {
			continue
		}
		var was, is int
		_, _ = fmt.Sscan(before[table], &was)
		_, _ = fmt.Sscan(after[table], &is)
		if is < was {
			r.report.problem("升級", fmt.Sprintf("v6 升級後 %s 從 %d 筆變成 %d 筆", table, was, is))
		}
		changed = append(changed, table)
	}
	if len(changed) > 0 {
		r.report.note("v6 升級時調整過內容的資料表：%s", strings.Join(changed, "、"))
	}
	r.report.pass("升級", fmt.Sprintf("v6 啟動並完成升級，%d 張資料表", len(after)))
}
