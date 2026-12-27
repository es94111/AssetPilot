package main

import (
	"archive/tar"
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"time"

	"filippo.io/age"

	"github.com/es94111/AssetPilot/server/internal/sealed"
)

// station 是一套有資料、設定好備份與 S3 照片的網站。
type station struct {
	*app
	s3     *s3
	key    *passkey
	photos map[string][]byte
	notes  []string
	mounts []string
	temp   string // /tmp 用的磁碟區，看得到有沒有殘留的暫存檔
	// backupKey 是離線保存的備份私鑰，網站只拿得到公鑰。
	backupKey *age.HybridIdentity
}

// easyToMiss 是資料目錄裡容易被忘記的機密檔案，內容都是 leftoverSecret。
var easyToMiss = []string{"SSL/Origin Certificates/server.key", ".env.bak", "assetpilot.apm.key"}

const leftoverSecret = "synthetic-leftover-secret"

func (l *lab) startStation(image string, extra ...string) *station {
	st := &station{s3: l.startS3(), photos: map[string][]byte{}, temp: l.volume("tmp")}
	key, err := age.GenerateHybridIdentity()
	l.must(err, "產生備份私鑰")
	st.backupKey = key
	db := l.postgres("postgres", image)
	data := l.volume("data")
	var plant strings.Builder
	for _, name := range easyToMiss {
		fmt.Fprintf(&plant, "mkdir -p \"$(dirname '/data/%[1]s')\" && printf %%s %[2]s > '/data/%[1]s' && ", name, leftoverSecret)
	}
	l.docker("run", "--rm", "--network", "none", "--volume", data+":/data", "--entrypoint", "sh", postgres17, "-c", plant.String()+"chown -R 1001:1001 /data")
	st.mounts = []string{"--volume", data + ":/app/data", "--volume", l.volume("uploads") + ":/app/uploads", "--volume", st.temp + ":/tmp"}
	st.app = l.startApp("app", l.image, db, slices.Concat(st.mounts, st.s3.environment(), []string{"--env", sealed.RecipientVar + "=" + key.Recipient().String()}, extra)...)
	st.key = st.setup()
	st.login(st.key)
	picture := photo(400)
	for i := range 6 {
		if i == 3 { // 前三張放本機，後三張放 S3
			st.api("PUT", "/api/admin/system-settings", 200, fields{"transactionPhotoStorage": "s3"})
		}
		note := fmt.Sprintf("備份前的交易 %d", i+1)
		st.notes = append(st.notes, note)
		st.photos[st.upload(st.addTransaction(note), picture)] = picture
	}
	l.check(st.db.query("assetpilot", "SELECT string_agg(storage || n, ',' ORDER BY storage) FROM (SELECT storage, count(*) n FROM transaction_attachments GROUP BY 1) x") == "local3,s33", "照片沒有分別存到本機與 S3")
	return st
}

type run struct {
	ID               string `json:"id"`
	Status           string `json:"status"`
	SnapshotID       string `json:"snapshotId"`
	ErrorCode        string `json:"errorCode"`
	MaintenanceError bool   `json:"maintenanceError"`
}

type backupStatus struct {
	LastRun     *run `json:"lastRun"`
	LastSuccess *run `json:"lastSuccess"`
}

func (a *app) backupStatus() backupStatus {
	b, err := json.Marshal(a.api("GET", "/api/database/restic", 200, nil))
	a.l.must(err, "讀取備份狀態")
	var s backupStatus
	a.l.must(json.Unmarshal(b, &s), "讀取備份狀態")
	return s
}

func (a *app) requestBackup() string {
	id, _ := a.api("POST", "/api/database/restic", 202, nil)["id"].(string)
	return id
}

// progress 直接從資料庫讀取一次備份的狀態。等待時不經過 API，才不會超過請求次數的上限。
func (a *app) progress(id string) string {
	out, _ := a.l.try("exec", a.db.name, "psql", "-X", "-U", "assetpilot", "-d", "assetpilot", "-Atc", "SELECT status FROM restic_backup_runs WHERE id = '"+id+"'")
	return out
}

// finished 等備份結束，回傳畫面上看到的結果。
func (a *app) finished(id string, limit time.Duration) run {
	a.l.eventually(limit, "備份結束", func() bool {
		a.l.check(a.running(), "備份期間容器自己停止了")
		s := a.progress(id)
		return s == "success" || s == "failed"
	})
	s := a.backupStatus()
	a.l.check(s.LastRun != nil && s.LastRun.ID == id, "畫面上最近一次的備份是 %+v，應為 %s", s.LastRun, id)
	return *s.LastRun
}

func (a *app) backup() run {
	r := a.finished(a.requestBackup(), 3*time.Minute)
	a.l.check(r.Status == "success", "備份失敗：%s", r.ErrorCode)
	a.settled()
	return r
}

// settled 等備份之後的清理與檢查做完。成功的紀錄會先寫入，清理還在背景進行。
func (a *app) settled() {
	a.l.eventually(3*time.Minute, "備份後的清理", func() bool { return !strings.Contains(a.processes(), "restic") && a.quiet() })
}

// quiet 確認清理的每個指令之間不是剛好沒有程序。
func (a *app) quiet() bool {
	time.Sleep(300 * time.Millisecond)
	return !strings.Contains(a.processes(), "restic")
}

type snapshot struct {
	ID   string   `json:"id"`
	Tags []string `json:"tags"`
}

func (s *s3) snapshots() []snapshot {
	var list []snapshot
	s.l.must(json.Unmarshal([]byte(s.restic("snapshots", "--json")), &list), "讀取快照清單")
	return list
}

// checkRepository 確認快照數量，並把備份庫的所有資料讀回來核對。
func (s *s3) checkRepository(want int) []snapshot {
	list := s.snapshots()
	s.l.check(len(list) == want, "應該有 %d 份快照，實際有 %d 份：%v", want, len(list), list)
	for _, one := range list {
		s.l.check(slices.Contains(one.Tags, "assetpilot-verified"), "快照 %s 沒有通過核對：%v", one.ID, one.Tags)
	}
	out := s.restic("check", "--read-data")
	s.l.check(strings.Contains(out, "no errors were found"), "restic check --read-data：%s", out)
	return list
}

// leftovers 列出 /tmp 裡備份留下的檔案。restic 的快取本來就會保留。
func (st *station) leftovers() string {
	out := st.l.docker("run", "--rm", "--network", "none", "--volume", st.temp+":/tmp", "--entrypoint", "find", postgres17, "/tmp", "-mindepth", "1", "-maxdepth", "1", "!", "-name", "assetpilot-restic-cache")
	return strings.TrimSpace(out)
}

// watchCommands 收集備份期間出現過的命令列，確認沒有任何密碼或金鑰。
func (st *station) watchCommands(until func() bool) []string {
	seen := map[string]bool{}
	id := regexp.MustCompile(`^\d+\s+`)
	st.l.eventually(3*time.Minute, "備份結束", func() bool {
		for line := range strings.Lines(st.processes()) {
			if line = strings.TrimSpace(line); id.MatchString(line) { // 略過標題
				seen[id.ReplaceAllString(line, "")] = true
			}
		}
		return until()
	})
	all := make([]string, 0, len(seen))
	for line := range seen {
		for _, secret := range []string{st.l.password, st.s3.secret, st.s3.key, st.s3.passphrase, "postgresql://"} {
			st.l.check(!strings.Contains(line, secret), "命令列出現機密：%s", line)
		}
		all = append(all, line)
	}
	slices.Sort(all)
	return all
}

func checkBackup(l *lab, image, major string) {
	st := l.startStation(image)
	// 先擋住上傳，再讓匯出停在鎖上，兩種程序都看得到。
	unlock := st.lockTable()
	id := st.requestBackup()
	exported := st.watchCommands(func() bool { return strings.Contains(st.processes(), "pg_dump") })
	st.s3.hold("PUT", "/data/")
	unlock()
	uploading := st.watchCommands(func() bool { return st.s3.waiting() > 0 })
	st.s3.release()
	rest := st.watchCommands(func() bool { return st.progress(id) != "running" })
	result := st.finished(id, time.Minute)
	l.check(result.Status == "success" && !result.MaintenanceError, "備份的結果是 %+v", result)
	st.settled()
	commands := slices.Concat(exported, uploading, rest)
	slices.Sort(commands)
	commands = slices.Compact(commands)
	l.check(slices.ContainsFunc(commands, func(c string) bool { return strings.Contains(c, "pg_dump") }), "沒有看到 pg_dump：%v", commands)
	l.say("按下立即備份後成功。備份期間看過 %d 種命令列，都沒有密碼或金鑰：\n    %s", len(commands), strings.Join(commands, "\n    "))
	before := st.db.contents("assetpilot")
	list := st.s3.checkRepository(1)
	l.check(list[0].ID == result.SnapshotID, "畫面上的快照是 %s，備份庫的是 %s", result.SnapshotID, list[0].ID)
	l.say("restic snapshots 剛好 1 份（%s），restic check --read-data 通過", list[0].ID[:12])
	l.check(st.leftovers() == "", "殘留的暫存檔：%s", st.leftovers())

	restored := st.restore(list[0].ID, image, major, before)
	restored.waitReady(time.Minute)
	restored.login(st.key)
	for _, note := range st.notes {
		l.check(restored.hasTransaction(note), "還原的環境看不到「%s」", note)
	}
	for path, want := range st.photos {
		restored.checkPhoto(path, want)
	}
	restored.addTransaction("還原後新增的交易")
	// 匯出資料庫時這次備份還在執行，還原後會接續它，找到已經核對過的快照就直接記為成功。
	again := restored.finished(id, time.Minute)
	l.check(again.Status == "success" && again.SnapshotID == list[0].ID, "還原的環境接續原本的備份後得到 %+v", again)
	restored.settled()
	restored.backup()
	st.s3.checkRepository(2)
	l.say("還原的環境可以用原本的登入與 Passkey 開啟 %d 張照片（本機與 S3），並完成一次新的備份", len(st.photos))
}

// lockTable 鎖住一張資料表，pg_dump 會停在這裡等。回傳的函式放開鎖。
func (st *station) lockTable() (unlock func()) {
	const tag = "smoke-lock"
	st.l.docker("exec", "--detach", "--env", "PGAPPNAME="+tag, st.db.name, "psql", "-X", "-U", "assetpilot", "-d", "assetpilot",
		"-c", "BEGIN; LOCK TABLE budgets IN ACCESS EXCLUSIVE MODE; SELECT pg_sleep(60)")
	st.l.eventually(10*time.Second, "鎖住資料表", func() bool {
		return st.db.query("assetpilot", "SELECT count(*) FROM pg_locks WHERE relation = 'budgets'::regclass AND mode = 'AccessExclusiveLock' AND granted") == "1"
	})
	return func() {
		st.db.query("assetpilot", "SELECT count(pg_terminate_backend(pid)) FROM pg_stat_activity WHERE application_name = '"+tag+"'")
	}
}

type manifest struct {
	Database struct {
		File   string `json:"file"`
		SHA256 string `json:"sha256"`
	} `json:"database"`
	Attachments []struct {
		ID        string `json:"id"`
		Storage   string `json:"storage"`
		LocalPath string `json:"localPath"`
		ObjectKey string `json:"objectKey"`
		File      string `json:"file"`
		SHA256    string `json:"sha256"`
	} `json:"attachments"`
}

// restore 依 docs/restic-backup.md 的「隔離還原」，把快照還原成一套新的環境。
func (st *station) restore(snapshotID, image, major string, want map[string]string) *app {
	l := st.l
	target := l.tempDir()
	l.must(os.Chmod(target, 0o777), "準備還原資料夾")
	// 1. 用備份庫的憑證還原到新的資料夾。
	out, err := l.try(append(st.s3.resticArgs("--volume", target+":/restore", "--user", fmt.Sprintf("%d:%d", os.Getuid(), os.Getgid())), "restore", snapshotID, "--target", "/restore", "--verify")...)
	l.must(err, "restic restore")
	found, err := filepath.Glob(filepath.Join(target, "tmp", "assetpilot-restic-*", "manifest.json"))
	l.check(err == nil && len(found) == 1, "還原的資料夾找不到 manifest.json：%s", out)
	dir := filepath.Dir(found[0])

	// 2. 核對雜湊，再匯入空的資料庫。
	var m manifest
	l.must(json.Unmarshal(l.read(found[0]), &m), "解析 manifest.json")
	l.check(sum(l.read(filepath.Join(dir, m.Database.File))) == m.Database.SHA256, "database.dump 的雜湊不符")
	for _, a := range m.Attachments {
		l.check(sum(l.read(filepath.Join(dir, a.File))) == a.SHA256, "附件 %s 的雜湊不符", a.ID)
	}
	tool := map[string]string{"17": "pg_restore", "19": "pg_restore-19"}[major]
	db := l.postgres("restored", image)
	pgRestore := func(args ...string) string {
		return l.docker(append([]string{"run", "--rm", "--network", l.network, "--platform", l.platform, "--volume", dir + ":/restore:ro", "--user", fmt.Sprintf("%d:%d", os.Getuid(), os.Getgid()),
			"--env", "PGHOST=restored", "--env", "PGUSER=assetpilot", "--env", "PGPASSWORD=" + l.password, "--entrypoint", tool, l.image}, args...)...)
	}
	toc := pgRestore("--list", "/restore/database.dump")
	for _, header := range []string{"Dumped from database version: " + major + ".", "Dumped by pg_dump version: " + major + "."} {
		l.check(strings.Contains(toc, header), "備份標頭沒有 %q", header)
	}
	schema := regexp.MustCompile(`(?m)^\d+; \d+ \d+ SCHEMA - public( .*)?\n`)
	l.must(os.WriteFile(filepath.Join(dir, "restore.list"), []byte(schema.ReplaceAllString(toc+"\n", "")), 0o644), "寫入還原清單")
	pgRestore("--dbname", "assetpilot", "--no-owner", "--no-privileges", "--exit-on-error", "--single-transaction", "--use-list", "/restore/restore.list", "/restore/database.dump")
	// 備份的執行紀錄在匯出之後才會改成成功，執行個體的回報時間也會繼續更新。
	tables, rows := l.same("還原後", db.contents("assetpilot"), want, "restic_backup_runs", "restic_backup_settings", "keyring_rotation_instances")
	l.say("用 %s 還原到空的 PostgreSQL %s，%d 張資料表、%d 筆資料逐表相同", tool, major, tables, rows)

	// 3. 解開上鎖的部分，放回同一個資料夾，再還原應用程式的資料與設定。
	settings := st.unlock(dir)
	var deployment struct {
		FileEnvironment map[string]string `json:"fileEnvironment"`
	}
	l.must(json.Unmarshal(settings, &deployment), "解析 deployment.json")
	l.check(deployment.FileEnvironment["JWT_SECRET"] != "", "上鎖的設定裡沒有 JWT_SECRET")
	var env strings.Builder
	for name, value := range deployment.FileEnvironment {
		fmt.Fprintf(&env, "%s=%s\n", name, value)
	}
	l.must(os.WriteFile(filepath.Join(dir, "data", ".env"), []byte(env.String()), 0o600), "寫入設定")
	// 4. 本機照片放回原本的相對位置，S3 的照片放到隔離的新桶。
	const isolated = "restored-photos"
	st.s3.store.exec("mkdir", "/data/"+isolated)
	for _, a := range m.Attachments {
		from := filepath.Join(dir, a.File)
		if a.Storage == "s3" {
			st.s3.store.exec("mkdir", "-p", filepath.Dir("/data/"+isolated+"/"+a.ObjectKey))
			l.docker("cp", from, st.s3.store.name+":/data/"+isolated+"/"+a.ObjectKey)
			db.query("assetpilot", "UPDATE transaction_attachments SET bucket = '"+isolated+"' WHERE id = '"+a.ID+"'")
			continue
		}
		to := filepath.Join(dir, "photos", a.LocalPath)
		l.must(os.MkdirAll(filepath.Dir(to), 0o755), "放回照片")
		l.must(os.WriteFile(to, l.read(from), 0o600), "放回照片")
	}
	data, uploads := l.volume("restored-data"), l.volume("restored-uploads")
	l.docker("run", "--rm", "--network", "none", "--volume", dir+":/from:ro", "--volume", data+":/data", "--volume", uploads+":/uploads", "--entrypoint", "sh", postgres17,
		"-c", "cp -a /from/data/. /data/ && mkdir -p /uploads/transaction-photos && cp -a /from/photos/. /uploads/transaction-photos/ && chown -R 1001:1001 /data /uploads")
	args := append([]string{"--volume", data + ":/app/data", "--volume", uploads + ":/app/uploads"}, st.s3.environment()...)
	args = append(args, "--env", "MEGA_S4_BUCKET="+isolated, "--env", sealed.RecipientVar+"="+st.backupKey.Recipient().String())
	restored := l.startApp("app-restored", l.image, db, args...)
	restored.cookie = st.cookie
	return restored
}

// unlock 用離線保存的私鑰打開快照裡上鎖的部分，放回同一個資料夾，回傳完整的 deployment.json。
// 打開之前先確認只有備份密語的人，在整份快照裡都找不到網站的密鑰。
func (st *station) unlock(dir string) []byte {
	l, archive := st.l, filepath.Join(dir, "secrets.tar.age")
	locked, err := age.Decrypt(bytes.NewReader(l.read(archive)), st.backupKey)
	l.must(err, "打開上鎖的檔案")
	opened := l.tempDir()
	root, err := os.OpenRoot(opened) // 檔名帶有 .. 或經過捷徑時，寫不到這個資料夾外面
	l.must(err, "準備解開的資料夾")
	defer func() { _ = root.Close() }()
	for files := tar.NewReader(locked); ; {
		h, err := files.Next()
		if errors.Is(err, io.EOF) {
			break
		}
		l.must(err, "讀取上鎖的檔案")
		name := filepath.Clean(h.Name)
		if h.Typeflag == tar.TypeDir {
			l.must(root.MkdirAll(name, 0o755), "解開資料夾")
			continue
		}
		b, err := io.ReadAll(files)
		l.must(err, "讀取上鎖的檔案")
		l.must(errors.Join(root.MkdirAll(filepath.Dir(name), 0o755), root.WriteFile(name, b, 0o644)), "解開檔案")
	}
	settings := l.read(filepath.Join(opened, "deployment.json"))
	var full struct {
		FileEnvironment map[string]string `json:"fileEnvironment"`
	}
	l.must(json.Unmarshal(settings, &full), "解析 deployment.json")

	secrets := []string{leftoverSecret}
	for _, name := range []string{"JWT_SECRET", "API_TOKEN_ENCRYPTION_KEY", "VAPID_PRIVATE_KEY"} {
		l.check(full.FileEnvironment[name] != "", "上鎖的設定裡沒有 %s", name)
		secrets = append(secrets, full.FileEnvironment[name])
	}
	count := 0
	l.must(filepath.WalkDir(dir, func(file string, e fs.DirEntry, err error) error {
		if err != nil || !e.Type().IsRegular() {
			return err
		}
		count++
		b := l.read(file)
		for _, secret := range secrets {
			l.check(!bytes.Contains(b, []byte(secret)), "%s 看得到密鑰", file)
		}
		return nil
	}), "檢查快照的內容")
	for _, name := range easyToMiss {
		l.check(string(l.read(filepath.Join(opened, "data", name))) == leftoverSecret, "解開後的 %s 不對", name)
	}
	l.must(filepath.WalkDir(opened, func(file string, e fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		relative, err := filepath.Rel(opened, file)
		if err != nil {
			return err
		}
		if target := filepath.Join(dir, relative); e.IsDir() {
			return os.MkdirAll(target, 0o755)
		} else {
			return os.WriteFile(target, l.read(file), 0o644)
		}
	}), "放回解開的檔案")
	l.say("沒有私鑰時，快照的 %d 個檔案都看不到登入、API、推播金鑰，也看不到憑證私鑰與舊的設定檔", count)
	return settings
}

func (l *lab) read(file string) []byte {
	b, err := os.ReadFile(file)
	l.must(err, "讀取檔案")
	return b
}

func sum(b []byte) string {
	h := sha256.Sum256(b)
	return hex.EncodeToString(h[:])
}
