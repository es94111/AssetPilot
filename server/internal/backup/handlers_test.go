package backup

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"io/fs"
	"mime/multipart"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// site 是登記了這四個路由的測試伺服器。
type site struct {
	http.Handler
	t testing.TB
	s *Service
}

func newSite(t testing.TB, db *store.Store, env map[string]string) *site {
	s := newService(t, db, env)
	return &site{router(s), t, s}
}

func (h *site) do(r *http.Request, user string) *httptest.ResponseRecorder {
	h.t.Helper()
	if user != "" {
		r.Header.Set("X-Test-User", user)
	}
	w := httptest.NewRecorder()
	h.ServeHTTP(w, r)
	return w
}

func (h *site) json(user, method, path, body string) *httptest.ResponseRecorder {
	h.t.Helper()
	r := httptest.NewRequestWithContext(h.t.Context(), method, path, strings.NewReader(body))
	r.Header.Set("Content-Type", "application/json; charset=utf-8")
	return h.do(r, user)
}

func upload(t testing.TB, file []byte, phrase string) *http.Request {
	t.Helper()
	var b bytes.Buffer
	w := multipart.NewWriter(&b)
	if err := w.WriteField("passphrase", phrase); err != nil {
		t.Fatal(err)
	}
	part, err := w.CreateFormFile("file", "backup.sql")
	if err != nil {
		t.Fatal(err)
	}
	if _, err := part.Write(file); err != nil {
		t.Fatal(err)
	}
	if err := w.Close(); err != nil {
		t.Fatal(err)
	}
	r := httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/api/database/import", &b)
	r.Header.Set("Content-Type", w.FormDataContentType())
	return r
}

type reply struct {
	OK     bool   `json:"ok"`
	Error  string `json:"error"`
	Code   string `json:"code"`
	Before string `json:"beforeRestorePath"`
}

// want 核對狀態碼、代碼，以及不能快取。
func want(t testing.TB, what string, w *httptest.ResponseRecorder, status int, code string) reply {
	t.Helper()
	var got reply
	_ = json.Unmarshal(w.Body.Bytes(), &got)
	if w.Code != status || got.Code != code && got.Error != code || w.Header().Get("Cache-Control") != "no-store" {
		t.Errorf("%s：得到 %d %.300s（%s），應為 %d %s", what, w.Code, w.Body, w.Header().Get("Cache-Control"), status, code)
	}
	return got
}

const phraseBody = `{"passphrase":"` + testPhrase + `"}`

func (h *site) folder() string {
	return filepath.Join(filepath.Dir(h.s.d.Env.Get("ENV_PATH")), "backups")
}

func (h *site) copies() []fs.DirEntry {
	files, _ := os.ReadDir(h.folder())
	return files
}

func (h *site) note() string {
	h.t.Helper()
	return testdb.One[string](h.t, h.s.d.Store, "SELECT note FROM fixture")
}

func prepareNote(t testing.TB, db *store.Store) {
	t.Helper()
	testdb.Exec(t, db, "CREATE TABLE fixture (note text NOT NULL)")
	testdb.Exec(t, db, "INSERT INTO fixture VALUES ('original')")
}

func TestOnlySuperAdmin(t *testing.T) {
	t.Parallel()
	h := newSite(t, testdb.New(t), nil)
	for _, op := range []string{"POST /api/database/export", "POST /api/database/import", "POST /api/database/mega-s4", "GET /api/database/restic", "PUT /api/database/restic", "POST /api/database/restic"} {
		method, path, _ := strings.Cut(op, " ")
		for user, status := range map[string]int{"": 401, "user": 403, "admin": 403, "readonly": 403} {
			if w := h.json(user, method, path, "{}"); w.Code != status || w.Header().Get("Cache-Control") != "no-store" {
				t.Errorf("%s 以 %q 呼叫：%d %s", op, user, w.Code, w.Header())
			}
		}
	}
	for op, want := range map[string]map[string]int{
		"GET /api/database/mega-s4": {"": 401, "user": 403, "readonly": 200, "admin": 200},
		"PUT /api/database/mega-s4": {"": 401, "user": 403, "readonly": 403, "admin": 400},
	} {
		method, path, _ := strings.Cut(op, " ")
		for user, status := range want {
			if w := h.json(user, method, path, "{}"); w.Code != status {
				t.Errorf("%s 以 %q 呼叫：%d %s", op, user, w.Code, w.Body)
			}
		}
	}
}

func TestExportAndRestoreRoutes(t *testing.T) {
	t.Parallel()
	h := newSite(t, testdb.New(t), nil)
	db := h.s.d.Store
	prepareNote(t, db)
	export := func() []byte {
		t.Helper()
		w := h.json("super", "POST", "/api/database/export", phraseBody)
		if w.Code != 200 || w.Header().Get("Cache-Control") != "no-store" || w.Header().Get("Content-Type") != "application/octet-stream" ||
			w.Header().Get("Content-Length") != "" ||
			!regexp.MustCompile(`^attachment; filename="assetpilot-postgres-backup-20261223040000-[a-f0-9-]{36}\.apb"$`).MatchString(w.Header().Get("Content-Disposition")) {
			t.Fatal(w.Code, w.Header())
		}
		return w.Body.Bytes()
	}
	archive := export()
	if bytes.Contains(archive, []byte("original")) || bytes.Equal(archive, export()) {
		t.Error("匯出的內容沒有加密，或兩次使用相同的亂數")
	}
	legacy := dumpText(t, h.s, SQLOptions{})

	for name, c := range map[string]struct {
		file   []byte
		phrase string
		state  string
	}{"加密檔": {archive, testPhrase, "before apb"}, "舊版 SQL": {[]byte(legacy), "another recovery phrase", "before sql"}} {
		testdb.Exec(t, db, "UPDATE fixture SET note = $1", c.state)
		w := h.do(upload(t, c.file, c.phrase), "super")
		got := want(t, name, w, 200, "")
		if !got.OK || h.note() != "original" {
			t.Fatal(name, "沒有還原：", w.Body)
		}
		if !regexp.MustCompile(`^backups/before-restore-20261223040000-[a-f\d-]{36}\.apb$`).MatchString(got.Before) {
			t.Error("回復副本的路徑：", got.Before)
		}
		path := filepath.Join(h.folder(), filepath.Base(got.Before))
		if info, err := os.Stat(path); err != nil || info.Mode().Perm() != 0o600 {
			t.Error("回復副本的權限應為 0600：", info, err)
		}
		saved, err := os.ReadFile(path)
		if err != nil {
			t.Fatal(err)
		}
		if sql, err := DecryptArchive(saved, c.phrase); err != nil || !strings.Contains(sql, c.state) {
			t.Error("回復副本沒有還原前的資料：", err)
		}
	}
	audits := testdb.One[string](t, db, "SELECT string_agg(action || result || role || metadata, E'\n') FROM data_operation_audit_log")
	if !strings.Contains(audits, "restore_backupsuccesssuper_admin{\"format\":") || strings.Contains(audits, "phrase") || strings.Contains(audits, "密語") {
		t.Error("稽核內容：", audits)
	}
}

// 下載途中出錯時要中斷連線，使用者才知道檔案不完整。
func TestInterruptedDownloadAborts(t *testing.T) {
	t.Parallel()
	h := newSite(t, testdb.New(t), nil)
	r := httptest.NewRequestWithContext(t.Context(), "POST", "/api/database/export", strings.NewReader(phraseBody))
	r.Header.Set("Content-Type", "application/json")
	r.Header.Set("X-Test-User", "super")
	defer func() {
		if p := recover(); p != http.ErrAbortHandler { //nolint:errorlint // recover 得到的是 any
			t.Error("應中斷連線，得到", p)
		}
	}()
	h.ServeHTTP(brokenWriter{httptest.NewRecorder()}, r)
}

type brokenWriter struct{ http.ResponseWriter }

func (brokenWriter) Write([]byte) (int, error) { return 0, errDisk }

func TestRejectedUploadsChangeNothing(t *testing.T) {
	t.Parallel()
	h := newSite(t, testdb.New(t), nil)
	db := h.s.d.Store
	prepareNote(t, db)
	archive, err := os.ReadFile(writeArchive(t, h.s))
	if err != nil {
		t.Fatal(err)
	}
	sql := dumpText(t, h.s, SQLOptions{})
	testdb.Exec(t, db, "UPDATE fixture SET note = 'current'")
	tampered := bytes.Clone(archive)
	tampered[len(tampered)-1] ^= 1
	newer := bytes.Clone(archive)
	newer[3] = '9'
	for _, c := range []struct {
		name, phrase string
		file         []byte
		status       int
		code         string
	}{
		{"沒有密語", "", []byte(sql), 400, "invalid_passphrase"},
		{"密語太短", "short", archive, 400, "invalid_passphrase"},
		{"空檔案", testPhrase, nil, 400, "invalid_file"},
		{"密語錯誤", "a different passphrase", archive, 400, "decryption_failed"},
		{"被竄改", testPhrase, tampered, 400, "decryption_failed"},
		{"截斷", testPhrase, archive[:len(archive)-1], 400, "decryption_failed"},
		{"新版格式", testPhrase, newer, 400, "unsupported_version"},
		{"只有檔頭", testPhrase, archive[:20], 400, "invalid_file"},
		{"不是備份", testPhrase, []byte("SELECT 1;"), 400, "invalid_file"},
		{"不是 UTF-8", testPhrase, append([]byte(sql), 0xff), 400, "invalid_file"},
		{"缺少結尾", testPhrase, []byte(strings.Replace(sql, "\nCOMMIT;", "", 1)), 400, "invalid_sql"},
		{"夾帶指令", testPhrase, []byte(strings.Replace(sql, "\nCOMMIT;", "\nDROP TABLE users;\nCOMMIT;", 1)), 400, "invalid_sql"},
		{"陳述式過多", testPhrase, []byte(backupHeader + "\nBEGIN;" + strings.Repeat(";", maxRestoreStatements) + "COMMIT;"), 422, "too_many_statements"},
	} {
		want(t, c.name, h.do(upload(t, c.file, c.phrase), "super"), c.status, c.code)
	}
	whole := upload(t, archive, testPhrase)
	body, err := io.ReadAll(whole.Body)
	if err != nil {
		t.Fatal(err)
	}
	clipped := httptest.NewRequestWithContext(t.Context(), "POST", "/api/database/import", bytes.NewReader(body[:len(body)-100]))
	clipped.Header.Set("Content-Type", whole.Header.Get("Content-Type"))
	want(t, "上傳不完整", h.do(clipped, "super"), 400, "incomplete_upload")
	want(t, "不是表單", h.json("super", "POST", "/api/database/import", phraseBody), 400, "invalid_request")

	lock, err := db.Pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	if _, err := lock.Exec(t.Context(), "SELECT pg_advisory_xact_lock(hashtextextended('assetpilot:database-restore', 0))"); err != nil {
		t.Fatal(err)
	}
	want(t, "別人正在還原", h.do(upload(t, archive, testPhrase), "super"), 409, "restore_in_progress")
	if err := lock.Rollback(t.Context()); err != nil {
		t.Fatal(err)
	}
	if files := h.copies(); len(files) > 0 || h.note() != "current" {
		t.Errorf("被拒絕的上傳留下了 %v，或改變了資料：%s", files, h.note())
	}
	for body, code := range map[string]string{
		`{}`: "invalid_passphrase", `null`: "invalid_passphrase", `[]`: "invalid_passphrase", `{"passphrase":1234567890123456}`: "invalid_passphrase",
		`{"passphrase":"0123456789abcdef\ud800"}`: "invalid_passphrase", `{"passphrase":"` + strings.Repeat("a", 9000) + `"}`: "invalid_passphrase", `{`: "invalid_request", ``: "invalid_request",
	} {
		want(t, fmt.Sprintf("匯出 %.40s", body), h.json("super", "POST", "/api/database/export", body), 400, code)
	}
}

// 還原途中失敗：確定已由資料庫還原時不重播副本，同時寫入的資料也不受影響。
func TestFailedRestoreRoute(t *testing.T) {
	t.Parallel()
	h := newSite(t, testdb.New(t), nil)
	db := h.s.d.Store
	prepareNote(t, db)
	before, table := contents(t, db), testdb.One[uint32](t, db, "SELECT 'fixture'::regclass::oid")
	sql := backupHeader + `
BEGIN;
DROP TABLE IF EXISTS "fixture" CASCADE;
CREATE TABLE "fixture" ("note" TEXT NOT NULL);
CREATE TABLE "introduced" ("note" TEXT NOT NULL);
DROP TABLE IF EXISTS "report_schedules" CASCADE;
CREATE TABLE "report_schedules" ("notify_email" BIGINT);
COMMIT;`
	got := want(t, "執行失敗", h.do(upload(t, []byte(sql), testPhrase), "super"), 422, "RESTORE_FAILED_ROLLED_BACK")
	after := contents(t, db)
	delete(before, "data_operation_audit_log")
	delete(after, "data_operation_audit_log")
	diff(t, "執行失敗", after, before)
	if testdb.One[uint32](t, db, "SELECT 'fixture'::regclass::oid") != table || got.Before == "" {
		t.Error("已經確定還原，不應再重播回復副本")
	}

	// 回復副本存不進去就不能開始還原。
	blocked := newSite(t, db, nil)
	if err := os.MkdirAll(filepath.Dir(blocked.folder()), 0o700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(blocked.folder(), []byte("不是資料夾"), 0o600); err != nil {
		t.Fatal(err)
	}
	want(t, "副本寫入失敗", blocked.do(upload(t, []byte(dumpText(t, h.s, SQLOptions{})), testPhrase), "super"), 500, "snapshot_failed")
	if testdb.One[uint32](t, db, "SELECT 'fixture'::regclass::oid") != table {
		t.Error("沒有回復副本卻執行了還原")
	}
	if got := testdb.One[string](t, db, "SELECT string_agg(result || ' ' || metadata, '|' ORDER BY result) FROM data_operation_audit_log WHERE action = 'restore_failed'"); !strings.Contains(got, `failed {"failure_stage":"before_restore_backup","failure_reason":"snapshot_failed"}`) ||
		!strings.Contains(got, `rolled_back {"failure_stage":"restore_postgres_sql"`) {
		t.Error("稽核內容：", got)
	}
}

// 資料庫已經完成 COMMIT，回覆卻在途中遺失：結果不明，要用加密的回復副本復原。
func TestLostCommitReplaysSnapshot(t *testing.T) {
	t.Parallel()
	real := testdb.New(t)
	fill(t, real, goBigint)
	prepareNote(t, real)
	before, shape := contents(t, real), structure(t, real)
	c := real.Pool.Config().ConnConfig
	cut := cutAfterCommit(t, net.JoinHostPort(c.Host, fmt.Sprint(c.Port)))
	through, err := store.OpenTimeout(t.Context(), fmt.Sprintf("postgres://%s:%s@%s/%s", c.User, c.Password, cut.addr, c.Database), 5, 10*time.Second)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(through.Pool.Close)
	// 這份備份不完整，沒有 Node 時會在提交前就被拒絕，所以用過渡期的設定。
	h := newSite(t, through, map[string]string{"DATABASE_URL": databaseURL(real), "LEGACY_URL": "http://127.0.0.1:1"})
	sql := backupHeader + `
BEGIN;
DROP TABLE IF EXISTS "fixture" CASCADE;
DROP TABLE IF EXISTS "users" CASCADE;
CREATE TABLE "introduced" ("note" TEXT NOT NULL);
COMMIT;`
	cut.armed.Store(true)
	want(t, "COMMIT 的回覆遺失", h.do(upload(t, []byte(sql), testPhrase), "super"), 422, "RESTORE_FAILED_ROLLED_BACK")
	if cut.armed.Load() || !cut.committed.Load() {
		t.Fatal("沒有重現 COMMIT 已完成但回覆遺失")
	}
	after := contents(t, real)
	delete(before, "data_operation_audit_log")
	delete(after, "data_operation_audit_log")
	diff(t, "重播副本", after, before)
	if structure(t, real) != shape {
		t.Error("重播副本後的結構和原本不同")
	}
}

// commitCutter 站在程式和資料庫中間。armed 之後，第一個 COMMIT 送到資料庫並完成，但不把回覆送回去。
type commitCutter struct {
	addr             string
	armed, committed atomic.Bool
}

func cutAfterCommit(t testing.TB, target string) *commitCutter {
	t.Helper()
	l, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = l.Close() })
	c := &commitCutter{addr: l.Addr().String()}
	go func() {
		for {
			client, err := l.Accept()
			if err != nil {
				return
			}
			go c.serve(client, target)
		}
	}()
	return c
}

func (c *commitCutter) serve(client net.Conn, target string) {
	defer func() { _ = client.Close() }()
	server, err := net.Dial("tcp", target)
	if err != nil {
		return
	}
	defer func() { _ = server.Close() }()
	var mu sync.Mutex
	cutting := false
	go func() {
		buf := make([]byte, 64<<10)
		for {
			n, err := client.Read(buf)
			if n > 0 {
				if bytes.Contains(buf[:n], []byte("commit\x00")) && c.armed.CompareAndSwap(true, false) {
					mu.Lock()
					cutting = true
					mu.Unlock()
				}
				if _, err := server.Write(buf[:n]); err != nil {
					return
				}
			}
			if err != nil {
				_ = server.Close()
				return
			}
		}
	}()
	buf := make([]byte, 64<<10)
	for {
		n, err := server.Read(buf)
		mu.Lock()
		stop := cutting
		mu.Unlock()
		if stop {
			c.committed.Store(bytes.Contains(buf[:n], []byte("COMMIT\x00")))
			return
		}
		if n > 0 {
			if _, err := client.Write(buf[:n]); err != nil {
				return
			}
		}
		if err != nil {
			return
		}
	}
}

func TestPruneSnapshots(t *testing.T) {
	t.Parallel()
	dir := t.TempDir()
	add := func(name string, days int) string {
		path := filepath.Join(dir, name)
		if err := os.WriteFile(path, nil, 0o600); err != nil {
			t.Fatal(err)
		}
		at := fixedNow.Add(-time.Duration(days) * 24 * time.Hour)
		if err := os.Chtimes(path, at, at); err != nil {
			t.Fatal(err)
		}
		return path
	}
	current := add(archiveName("before-restore", fixedNow), 0)
	keep := []string{current, add("before-restore-20261201000000.sql", 1), add(archiveName("before-restore", fixedNow), 2), add(archiveName("before-restore", fixedNow), 3), add("my-own-backup.sql", 900), add("before-restore-20200101000000.sql.bak", 900)}
	add(archiveName("before-restore", fixedNow), 91) // 在最新四份之內，但超過 90 天
	add(archiveName("before-restore", fixedNow), 92)
	pruneSnapshots(current, fixedNow)
	files, err := os.ReadDir(dir)
	if err != nil || len(files) != len(keep) {
		t.Errorf("剩下 %v，應保留 %v", files, keep)
	}
	for _, path := range keep {
		if _, err := os.Stat(path); err != nil {
			t.Error(err)
		}
	}
}
