package backup

import (
	"bytes"
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"maps"
	"net/http"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/attachments"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const photo = "synthetic encrypted photograph"

// resticSite 準備一個可以備份的環境：假的備份庫、資料目錄，以及本機和 S3 各一張照片。
type resticSite struct {
	*site
	repo   *resticRepo
	files  fakeRepo
	data   string
	photos string
}

func newResticSite(t testing.TB, db *store.Store, extra map[string]string) *resticSite {
	t.Helper()
	root := t.TempDir()
	r := &resticSite{files: fakeRepo(filepath.Join(root, "repo")), data: filepath.Join(root, "data"), photos: filepath.Join(root, "data", "photos")}
	for _, dir := range []string{string(r.files), r.photos} {
		if err := os.MkdirAll(dir, 0o700); err != nil {
			t.Fatal(err)
		}
	}
	env := map[string]string{
		"PATH": fakeTools(t), "HOME": root, "TMPDIR": root,
		"ENV_PATH": filepath.Join(r.data, ".env"), "ASSETPILOT_RESTIC_DATA_DIR": r.data, "TRANSACTION_PHOTO_LOCAL_DIR": r.photos,
		"PHOTO_MASTER_KEY":      base64.StdEncoding.EncodeToString(bytes.Repeat([]byte{42}, 32)),
		"MEGA_S4_ACCESS_KEY_ID": "photo-id", "MEGA_S4_SECRET_ACCESS_KEY": "photo-secret", "MEGA_S4_BUCKET": "photos",
		"ASSETPILOT_RESTIC_ENDPOINT": "https://s3.eu-amsterdam-1.megas4.com", "ASSETPILOT_RESTIC_REGION": "us-east-2", "ASSETPILOT_RESTIC_BUCKET": "restic-fixture",
		"ASSETPILOT_RESTIC_ACCESS_KEY_ID": "fixture-id", "ASSETPILOT_RESTIC_SECRET_ACCESS_KEY": "fixture-restic-secret", "ASSETPILOT_RESTIC_PASSWORD": "fixture-restic-password",
	}
	maps.Copy(env, extra)
	r.site = newSite(t, db, env)
	r.repo = resticRepository(r.s.d.Env)
	if r.repo == nil {
		t.Fatal("備份庫的設定不完整")
	}
	r.repo.url = string(r.files) // 假的 restic 用本機資料夾
	return r
}

func (r *resticSite) write(name, content string) {
	r.t.Helper()
	if err := errors.Join(os.MkdirAll(filepath.Dir(name), 0o700), os.WriteFile(name, []byte(content), 0o600)); err != nil {
		r.t.Fatal(err)
	}
}

// attach 新增一張加密的照片。
func (r *resticSite) attach(id, storage string) []byte {
	r.t.Helper()
	db := r.s.d.Store
	sealed, err := attachments.From(r.s.d).EncryptPhoto(r.t.Context(), "owner", []byte(photo))
	if err != nil || bytes.Contains(sealed, []byte(photo)) {
		r.t.Fatal("照片沒有加密：", err)
	}
	var local, key, bucketName, endpoint *string
	name := id + ".enc"
	if storage == "local" {
		local = &name
		r.write(filepath.Join(r.photos, name), string(sealed))
	} else {
		bucketName, endpoint, key = new(string), new(string), &name
		*bucketName, *endpoint = "photos", "https://s3.eu-central-1.s4.mega.io"
		r.s.bucket().mu.Lock()
		r.s.bucket().objects = map[string][]byte{"/photos/" + name: sealed}
		r.s.bucket().mu.Unlock()
	}
	testdb.Exec(r.t, db, `INSERT INTO transaction_attachments (id, user_id, transaction_id, storage, local_path, object_key, bucket, endpoint, filename, mime_type, byte_size, created_at)
		VALUES ($1, 'owner', 'tx', $2, $3, $4, $5, $6, 'receipt.jpg', 'image/jpeg', $7, 1)`, id, storage, local, key, bucketName, endpoint, len(photo))
	return sealed
}

func (r *resticSite) seed() {
	r.t.Helper()
	testdb.User(r.t, r.s.d.Store, "owner")
	testdb.Exec(r.t, r.s.d.Store, `INSERT INTO transactions (id, user_id, type, amount, currency, date) VALUES ('tx', 'owner', 'expense', 197, 'TWD', '2026-01-01')`)
}

func (r *resticSite) request(status int) string {
	r.t.Helper()
	w := r.json("super", "POST", "/api/database/restic", "")
	var got struct {
		ID string `json:"id"`
	}
	if err := json.Unmarshal(w.Body.Bytes(), &got); err != nil || w.Code != status {
		r.t.Fatalf("要求備份得到 %d %s", w.Code, w.Body)
	}
	return got.ID
}

func (r *resticSite) tick() {
	r.t.Helper()
	if err := r.s.tick(r.t.Context(), r.repo, r.s.d.NowMS()); err != nil {
		r.t.Fatal(err)
	}
}

func (r *resticSite) status() *resticStatus {
	r.t.Helper()
	status, err := r.s.status(r.t.Context())
	if err != nil {
		r.t.Fatal(err)
	}
	return status
}

func (r *resticSite) log() string {
	b, _ := os.ReadFile(r.files.path("log"))
	return string(b)
}

func (r *resticSite) count(tag string) (n int) {
	for _, s := range r.files.list() {
		if s.has(tag) {
			n++
		}
	}
	return n
}

func (r *resticSite) noStage() {
	r.t.Helper()
	var ids []string
	rows, err := r.s.d.Store.Pool.Query(r.t.Context(), "SELECT id FROM restic_backup_runs")
	if err == nil {
		for rows.Next() {
			var id string
			err = errors.Join(err, rows.Scan(&id))
			ids = append(ids, id)
		}
		err = errors.Join(err, rows.Err())
	}
	if err != nil {
		r.t.Fatal(err)
	}
	for _, id := range ids {
		if _, err := os.Stat(filepath.Join(os.TempDir(), "assetpilot-restic-"+id)); !errors.Is(err, fs.ErrNotExist) {
			r.t.Errorf("沒有清掉 %s 的暫存資料夾：%v", id, err)
		}
	}
}

func TestResticBackupContents(t *testing.T) {
	t.Parallel()
	outside := filepath.Join(t.TempDir(), "ca.pem")
	r := newResticSite(t, testdb.New(t), nil)
	// 只換掉備份讀到的設定。金鑰環沿用原本的設定，測試不必模擬 OpenBao。
	env := map[string]string{
		"KEYRING_ROOT_KEK_PROVIDER": "openbao", "KEYRING_ROOT_KEK": "synthetic-root", "OPENBAO_TOKEN": "synthetic-bao-token", "OPENBAO_ADDR": "https://bao.example.test",
		"APPLE_PRIVATE_KEY": "synthetic-apple", "NODE_EXTRA_CA_CERTS": outside, "UNRELATED": "synthetic-unrelated",
	}
	for _, name := range r.s.d.Env.Names() {
		env[name] = r.s.d.Env.Get(name)
	}
	r.s.d.Env = config.FromMap(env)
	r.seed()
	r.write(outside, "synthetic CA")
	sealed := map[string][]byte{"photo": r.attach("photo", "local"), "remote": r.attach("remote", "s3")}
	r.write(filepath.Join(r.data, "notes", "fixture"), "fixture data volume")
	r.write(filepath.Join(r.data, ".env"), "OPENBAO_TOKEN=synthetic-file-token\nSMTP_HOST=\"mail.example\"\n")
	r.write(filepath.Join(r.data, ".env.123.01234567-89ab-4cde-8f01-23456789abcd.tmp"), "KEYRING_ROOT_KEK=synthetic-interrupted")
	r.write(filepath.Join(r.data, ".cache", "x"), "cache")

	id := r.request(202)
	if w := r.json("super", "POST", "/api/database/restic", ""); w.Code != 409 || !strings.Contains(w.Body.String(), "backup_in_progress") {
		t.Error("已有備份在等待：", w.Code, w.Body)
	}
	select {
	case <-r.s.ResticWake():
	default:
		t.Error("手動要求後應通知排程器")
	}
	r.tick()
	r.noStage()
	success := r.status().LastSuccess
	if success == nil || success.ID != id || success.KnownGaps != 0 || success.SnapshotID == nil || r.count(verifiedTag) != 1 || r.count(pendingTag) != 0 {
		t.Fatalf("備份沒有成功：%+v %+v", r.status().LastRun, r.files.list())
	}
	saved := r.files.list()[0]
	folder := filepath.Join(r.files.path("data"), saved.ID, saved.Paths[0])
	read := func(name string) []byte {
		t.Helper()
		b, err := os.ReadFile(filepath.Join(folder, name))
		if err != nil {
			t.Error(err)
		}
		return b
	}
	var m manifest
	if err := json.Unmarshal(read("manifest.json"), &m); err != nil || m.RunID != id || len(m.Attachments) != 2 {
		t.Fatalf("%v %+v", err, m)
	}
	if dump := read("database.dump"); string(dump) != "PGDMP attachments=2" || hexSum(dump) != m.Database.SHA256 {
		t.Errorf("資料庫匯出檔：%s", dump)
	}
	for _, a := range m.Attachments {
		stored := read(a.File)
		if !bytes.Equal(stored, sealed[a.ID]) || a.SHA256 != hexSum(stored) || *a.Bytes != len(stored) {
			t.Errorf("%s 的內容和原檔不同", a.ID)
		}
		if plain, err := attachments.From(r.s.d).DecryptPhoto(t.Context(), "owner", stored); err != nil || string(plain) != photo {
			t.Errorf("%s 解不回原本的照片：%v", a.ID, err)
		}
	}
	if string(read("data/notes/fixture")) != "fixture data volume" {
		t.Error("少了資料目錄的檔案")
	}
	var d deployment
	text := read("deployment.json")
	if err := json.Unmarshal(text, &d); err != nil {
		t.Fatal(err)
	}
	if d.FileEnvironment["SMTP_HOST"] != "mail.example" || d.RuntimeEnvironment["APPLE_PRIVATE_KEY"] != "synthetic-apple" || d.RuntimeEnvironment["OPENBAO_ADDR"] == "" {
		t.Errorf("部署設定不完整：%s", text)
	}
	if len(d.ExternalTLSFiles) != 1 || d.ExternalTLSFiles[0].OriginalPath != outside || string(read(d.ExternalTLSFiles[0].File)) != "synthetic CA" {
		t.Error("少了資料目錄以外的憑證：", d.ExternalTLSFiles)
	}
	// 不該出現的內容，任何檔案都不能有。
	if err := filepath.WalkDir(folder, func(file string, e fs.DirEntry, err error) error {
		if err != nil || e.IsDir() {
			return err
		}
		b, err := os.ReadFile(file)
		for _, secret := range []string{"synthetic-root", "synthetic-bao-token", "synthetic-file-token", "synthetic-interrupted", "synthetic-unrelated", "fixture-restic-password", photo} {
			if bytes.Contains(b, []byte(secret)) {
				t.Errorf("%s 含有不該備份的內容 %s", e.Name(), secret)
			}
		}
		return err
	}); err != nil {
		t.Fatal(err)
	}
	for _, secret := range []string{"fixture-restic-password", "fixture-restic-secret"} {
		if strings.Contains(r.log(), secret) {
			t.Error("命令列出現了憑證")
		}
	}
	if !strings.Contains(r.log(), "restore "+saved.ID+" --target") {
		t.Error("上傳後沒有讀回核對")
	}
}

// 失敗的原因要寫進紀錄，也不能影響之後的備份。
func TestResticFailures(t *testing.T) {
	t.Parallel()
	r := newResticSite(t, testdb.New(t), nil)
	db := r.s.d.Store
	r.seed()
	good := *r.repo
	fail := func(what, code string) {
		t.Helper()
		r.request(202)
		r.tick()
		last := r.status().LastRun
		if last.Status != "failed" || last.ErrorCode == nil || *last.ErrorCode != code {
			t.Errorf("%s：得到 %+v，應為 %s", what, last, code)
		}
		r.noStage()
		*r.repo = good
	}
	r.repo.url = filepath.Join(t.TempDir(), "missing")
	fail("備份庫不存在", "repository_not_initialized")
	r.repo.password = "wrong"
	fail("密語錯誤", "repository_credentials_invalid")
	r.repo.env = config.FromMap(map[string]string{"PATH": t.TempDir()})
	fail("沒有執行檔", "restic_unavailable")
	r.write(r.files.path("fail-backup"), "3")
	fail("快照不完整", "snapshot_incomplete")
	r.write(r.files.path("fail-restore"), "1")
	fail("讀回核對失敗", "repository_unavailable")
	r.attach("photo", "local")
	if err := os.Remove(filepath.Join(r.photos, "photo.enc")); err != nil {
		t.Fatal(err)
	}
	fail("附件不見", "attachment_missing")
	r.write(filepath.Join(r.photos, "photo.enc"), "APX1 損壞的內容，長度足夠但是金鑰解不開，所以一定要失敗")
	fail("附件解不開", "attachment_decryption_failed")
	if n := r.count(verifiedTag); n != 0 {
		t.Errorf("失敗的備份留下了 %d 份已驗證的快照", n)
	}

	// 管理員逐筆確認過的缺件才可以略過，原因也要相符。
	known := func(gaps string) dbq.ResticBackupRun {
		other := newResticSite(t, db, map[string]string{"ASSETPILOT_RESTIC_KNOWN_GAPS": gaps, "TRANSACTION_PHOTO_LOCAL_DIR": r.photos})
		id := other.request(202)
		other.tick()
		rows, err := db.Pool.Query(t.Context(), "SELECT * FROM restic_backup_runs WHERE id = $1", id)
		if err != nil {
			t.Fatal(err)
		}
		run, err := pgx.CollectExactlyOneRow(rows, pgx.RowToStructByPos[dbq.ResticBackupRun])
		if err != nil {
			t.Fatal(err)
		}
		return run
	}
	if got := known(`{"photo":"missing_file"}`); got.Status != "failed" {
		t.Error("原因不符的缺件不能略過：", got)
	}
	if got := known(`{"photo":"typo"}`); got.ErrorCode == nil || *got.ErrorCode != "invalid_known_gaps" {
		t.Error("缺件設定寫錯：", got)
	}
	if got := known(`{"photo":"decrypt_failed"}`); got.Status != "success" || got.KnownGaps != 1 {
		t.Error("確認過的缺件應可備份：", got)
	}
	// 別人占著備份庫時先等待，再清掉過期的鎖重試一次。
	r.write(r.files.path("fail-snapshots"), "11")
	testdb.Exec(t, db, "DELETE FROM transaction_attachments")
	r.request(202)
	r.tick()
	if !strings.Contains(r.log(), "unlock") {
		t.Error("遇到鎖之後沒有清理過期的鎖")
	}
}

func TestResticConnectionFailure(t *testing.T) {
	t.Parallel()
	r := newResticSite(t, testdb.New(t), map[string]string{"DIRECT_URL": "postgresql://fixture@127.0.0.1:1/fixture"})
	r.request(202)
	r.tick()
	if last := r.status().LastRun; last.Status != "failed" || last.ErrorCode == nil || *last.ErrorCode != "database_connection_failed" {
		t.Errorf("%+v", last)
	}
	if !strings.Contains(r.log(), "prune") || testdb.One[int64](t, r.s.d.Store, "SELECT last_pruned_at FROM restic_backup_settings") < fixedNow.UnixMilli() {
		t.Error("維護連線失敗時仍要檢查並回收備份庫：", r.log())
	}
	pooled := newResticSite(t, r.s.d.Store, map[string]string{"DIRECT_URL": "postgresql://fixture@unused.pooler.supabase.com:5432/fixture?port=6543"})
	want(t, "交易型代理", pooled.json("super", "POST", "/api/database/restic", ""), 503, "database_session_required")
	unset := newSite(t, r.s.d.Store, nil)
	want(t, "沒有備份庫", unset.json("super", "POST", "/api/database/restic", ""), 503, "repository_not_configured")
}

// 上傳後、核對前被中斷：保持執行中，下一輪丟掉不完整的快照重新備份。
func TestInterruptedBackupResumes(t *testing.T) {
	t.Parallel()
	for name, interrupt := range map[string]func(t *testing.T, r *resticSite, cancel func()){
		"程式關閉": func(_ *testing.T, _ *resticSite, cancel func()) { cancel() },
		"鎖的連線中斷": func(t *testing.T, r *resticSite, _ func()) {
			if n := testdb.One[int](t, r.s.d.Store, `SELECT count(pg_terminate_backend(pid)) FROM (SELECT DISTINCT pid FROM pg_locks
				WHERE locktype = 'advisory' AND database = (SELECT oid FROM pg_database WHERE datname = current_database())) x`); n != 1 {
				t.Errorf("中斷了 %d 條連線", n)
			}
		},
	} {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			r := newResticSite(t, testdb.New(t), nil)
			r.seed()
			r.attach("photo", "local")
			id := r.request(202)
			r.write(r.files.path("stop-backup"), "")
			ctx, cancel := context.WithCancel(t.Context())
			defer cancel()
			done := make(chan error, 1)
			go func() { done <- r.s.tick(ctx, r.repo, r.s.d.NowMS()) }()
			waitFor(t, "上傳快照", func() bool { _, err := os.Stat(r.files.path("stopped-backup")); return err == nil })
			// 備份期間不能還原資料庫。
			if err := r.s.WithRestoreLock(t.Context(), func(context.Context) error { return nil }); err == nil {
				t.Error("備份期間拿到了還原鎖")
			}
			interrupt(t, r, cancel)
			select {
			case err := <-done:
				if err != nil {
					t.Error(err)
				}
			case <-time.After(20 * time.Second):
				t.Fatal("中斷後沒有停止")
			}
			if last := r.status().LastRun; last.Status != "running" || r.count(pendingTag) != 1 {
				t.Fatalf("中斷後應保持執行中：%+v", last)
			}
			r.noStage()
			if err := os.Remove(r.files.path("stop-backup")); err != nil {
				t.Fatal(err)
			}
			r.tick()
			if last := r.status().LastSuccess; last == nil || last.ID != id || r.count(pendingTag) != 0 || r.count(verifiedTag) != 1 {
				t.Errorf("沒有接續完成：%+v %+v", last, r.files.list())
			}
		})
	}
}

func TestResticSchedule(t *testing.T) {
	t.Parallel()
	r := newResticSite(t, testdb.New(t), nil)
	r.seed()
	put := func(body string) string {
		t.Helper()
		w := r.json("super", "PUT", "/api/database/restic", body)
		if w.Code != http.StatusOK {
			t.Fatal(w.Code, w.Body)
		}
		return w.Body.String()
	}
	want(t, "份數太少", r.json("super", "PUT", "/api/database/restic", `{"enabled":true,"intervalHours":8,"retentionDays":14,"minimumSnapshots":7}`), 400, "invalid_settings")
	got := put(`{"enabled":true,"intervalHours":8,"retentionDays":14,"minimumSnapshots":8}`)
	current, next := resticWindow(fixedNow.UnixMilli(), 8) // 現在是臺北 12:00，時段是 08:00 與 16:00
	if got != fmt.Sprintf(`{"configured":true,"settings":{"enabled":true,"intervalHours":8,"retentionDays":14,"minimumSnapshots":8},"nextRunAt":%d,"lastRun":null,"lastSuccess":null}`, next) {
		t.Error(got)
	}
	runs := func(now int64) int {
		t.Helper()
		if err := r.s.tick(t.Context(), r.repo, now); err != nil {
			t.Fatal(err)
		}
		return testdb.One[int](t, r.s.d.Store, "SELECT count(*) FROM restic_backup_runs WHERE source = 'scheduled'")
	}
	if n := runs(fixedNow.UnixMilli()); n != 0 {
		t.Error("啟用以前的時段不必補做")
	}
	if n := runs(next - 1); n != 0 {
		t.Error("還沒到時間就備份了")
	}
	if a, b := runs(next), runs(next+1000); a != 1 || b != 1 {
		t.Errorf("同一個時段應只備份一次：%d、%d", a, b)
	}
	if started := testdb.One[int64](t, r.s.d.Store, "SELECT schedule_started_at FROM restic_backup_settings"); started < fixedNow.UnixMilli() || current >= started {
		t.Error("啟用時間：", started)
	}
}

// 兩個程式（這裡是 20 個）同時到了備份時間，只能有一個備份。對照組拿掉工作階段鎖。
func TestOneBackupPerSlot(t *testing.T) {
	for _, locked := range []bool{false, true} {
		t.Run(fmt.Sprintf("上鎖=%t", locked), func(t *testing.T) {
			db := testdb.NewSize(t, testdb.Workers)
			if !locked {
				testdb.Exec(t, db, `CREATE FUNCTION public.pg_try_advisory_lock(bigint) RETURNS boolean LANGUAGE sql AS 'SELECT true'`)
				testdb.Exec(t, db, `ALTER DATABASE `+ident(testdb.One[string](t, db, "SELECT current_database()"))+` SET search_path = public, pg_catalog`)
				db.Pool.Reset()
			}
			first := newResticSite(t, db, nil)
			first.seed()
			id := first.request(202)
			testdb.Warm(t, db, testdb.Workers)
			// 每個程序都有自己的 Service。上傳時停住，直到每個都已結束或也走到上傳。
			first.write(first.files.path("stop-backup"), "")
			ctx, cancel := context.WithCancel(t.Context())
			defer cancel()
			finished := make(chan error, testdb.Workers)
			for range testdb.Workers {
				s := serviceWith(t, db, first.s.d.Env)
				go func() { finished <- s.tick(ctx, first.repo, s.d.NowMS()) }()
			}
			count := func(text string) int { return strings.Count(first.log(), text) }
			started := func() int { return count("--tag " + verifiedTag + "," + runTag(id)) } // 每個開始備份的程式都先查一次
			waitFor(t, "其他程式都結束，或另一個也開始備份", func() bool {
				return started() > 1 || len(finished) == testdb.Workers-1 && count(" backup ") == 1
			})
			got := started()
			cancel()
			for range testdb.Workers {
				if err := <-finished; err != nil && locked {
					t.Error(err)
				}
			}
			if locked != (got == 1) {
				t.Errorf("上鎖=%t 時有 %d 個程式開始備份", locked, got)
			}
		})
	}
}

// 照 14 天與至少 8 份的規則清理，沒有紀錄的快照一律保留。
func TestResticRetention(t *testing.T) {
	t.Parallel()
	r := newResticSite(t, testdb.New(t), nil)
	add := func(run string, days int, tag string) fakeSnapshot {
		return fakeSnapshot{ID: hexSum([]byte(run)), Time: fixedNow.Add(-time.Duration(days) * 24 * time.Hour), Paths: []string{"/x"}, Tags: []string{tag, runTag(run)}}
	}
	records := map[string]runRecord{"lost": {status: "failed"}, "other": {status: "success", snapshotID: "不是這一份"}}
	list := []fakeSnapshot{add("lost", 0, verifiedTag), add("unknown", 400, verifiedTag), add("other", 300, verifiedTag), add("stale", 20, pendingTag), add("fresh", 2, pendingTag)}
	for _, days := range []int{0, 2, 3, 20, 21, 22, 23, 24, 25, 26, 27, 28} {
		s := add(fmt.Sprintf("age-%d", days), days, verifiedTag)
		list = append(list, s)
		records[fmt.Sprintf("age-%d", days)] = runRecord{"success", s.ID}
	}
	if err := r.files.save(list); err != nil {
		t.Fatal(err)
	}
	settings := resticSettings{RetentionDays: 14, MinimumSnapshots: 8}
	if err := r.repo.retain(t.Context(), settings, func([]string) (map[string]runRecord, error) { return records, nil }); err != nil {
		t.Fatal(err)
	}
	if err := r.repo.prune(t.Context(), 14, fixedNow); err != nil {
		t.Fatal(err)
	}
	var left []string
	for _, s := range r.files.list() {
		for _, tag := range s.Tags {
			if run, ok := strings.CutPrefix(tag, runTagPrefix); ok {
				left = append(left, run)
			}
		}
	}
	slices.Sort(left)
	if want := []string{"age-0", "age-2", "age-20", "age-21", "age-22", "age-23", "age-24", "age-3", "fresh", "lost", "other", "unknown"}; !slices.Equal(left, want) {
		t.Errorf("剩下 %v，應為 %v", left, want)
	}
	if r.count(pendingTag+","+runTag("lost")) != 1 {
		t.Error("記錄為失敗的快照應改回待確認")
	}
}

func TestResticRepositorySettings(t *testing.T) {
	t.Parallel()
	base := map[string]string{
		"ASSETPILOT_RESTIC_ENDPOINT": "https://s3.eu-amsterdam-1.megas4.com/", "ASSETPILOT_RESTIC_BUCKET": " assetpilot-restic ", "ASSETPILOT_RESTIC_REGION": "us-east-2",
		"ASSETPILOT_RESTIC_PASSWORD": "p", "ASSETPILOT_RESTIC_ACCESS_KEY_ID": "a", "ASSETPILOT_RESTIC_SECRET_ACCESS_KEY": "s",
	}
	if repo := resticRepository(config.FromMap(base)); repo == nil || repo.url != "s3:https://s3.eu-amsterdam-1.megas4.com/assetpilot-restic/assetpilot" {
		t.Error(repo)
	}
	for name, value := range map[string]string{
		"TRANSACTION_PHOTO_S3_BUCKET": "assetpilot-restic", "MEGA_S4_BUCKET": "assetpilot-restic", "S3_BUCKET": "assetpilot-restic",
		"ASSETPILOT_RESTIC_ENDPOINT": "https://s3.eu-amsterdam-1.megas4.com.other.example", "ASSETPILOT_RESTIC_BUCKET": "A", "ASSETPILOT_RESTIC_REGION": "", "ASSETPILOT_RESTIC_PASSWORD": "  ",
	} {
		changed := maps.Clone(base)
		changed[name] = value
		if repo := resticRepository(config.FromMap(changed)); repo != nil {
			t.Errorf("%s=%q 應視為沒有設定", name, value)
		}
	}
}

// 檢查憑證卻沒有指定信任哪一份時，要替 pg_dump 準備系統憑證加上自訂的憑證。
func TestSystemCAs(t *testing.T) {
	t.Parallel()
	for want, list := range map[bool][][]string{
		true:  {{"PGSSLMODE=verify-full"}},
		false: {{"PGSSLMODE=disable"}, {"PGSSLMODE=require"}, {"PGSSLMODE=verify-full", "PGSSLROOTCERT=/x"}},
	} {
		for _, variables := range list {
			if got := needsSystemCAs(variables); got != want {
				t.Errorf("%v：得到 %t", variables, got)
			}
		}
	}
	dir := t.TempDir()
	file := func(name, content string) string {
		if err := os.WriteFile(filepath.Join(dir, name), []byte(content), 0o600); err != nil {
			t.Fatal(err)
		}
		return filepath.Join(dir, name)
	}
	env := map[string]string{"SSL_CERT_FILE": file("system", "SYSTEM"), "NODE_EXTRA_CA_CERTS": file("extra", "EXTRA")}
	target := filepath.Join(dir, "roots")
	if err := writeSystemCAs(config.FromMap(env), target); err != nil {
		t.Fatal(err)
	}
	if b, err := os.ReadFile(target); err != nil || string(b) != "SYSTEM\nEXTRA" {
		t.Errorf("%q %v", b, err)
	}
	if err := writeSystemCAs(config.FromMap(map[string]string{"SSL_CERT_FILE": filepath.Join(dir, "missing")}), target); err == nil {
		t.Error("找不到系統憑證時不能產生空的檔案")
	}
}
