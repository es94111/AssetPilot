package photobatch_test

import (
	"bytes"
	"context"
	"encoding/base64"
	"image"
	"image/png"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/backup"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapp"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const (
	compress = "/api/admin/transaction-photos/compress"
	encrypt  = "/api/admin/transaction-photos/encrypt"
	busy     = `{"error":"資料庫備份、還原或照片維護中，請稍後再試。"}`
)

// bucket 是放在記憶體的 S3。
type bucket struct {
	mu      sync.Mutex
	objects map[string][]byte
}

func (*bucket) SimulatesNetwork() {}

func (b *bucket) RoundTrip(r *http.Request) (*http.Response, error) {
	b.mu.Lock()
	defer b.mu.Unlock()
	key := r.URL.Path[strings.LastIndex(r.URL.Path, "/")+1:]
	body, status := b.objects[key], http.StatusOK
	switch {
	case r.Method == http.MethodPut:
		b.objects[key], _ = io.ReadAll(r.Body)
		body = nil
	case body == nil:
		status = http.StatusNotFound
	}
	return &http.Response{StatusCode: status, Header: http.Header{}, Body: io.NopCloser(bytes.NewReader(body)), ContentLength: int64(len(body))}, nil
}

func site(t *testing.T, env map[string]string) (*testapp.App, *store.Store, *bucket) {
	t.Helper()
	s, b := testdb.New(t), &bucket{objects: map[string][]byte{}}
	testapp.User(t, s, "admin", "super")
	testapp.User(t, s, "reader", "readonly")
	testapp.User(t, s, "u1", "")
	testdb.Exec(t, s, "INSERT INTO transactions (id, user_id, type, amount, date) VALUES ('tx', 'u1', 'expense', 1, '2026-12-01')")
	return testapp.New(t, s, testapp.Options{Env: env, HTTP: b}), s, b
}

func attach(t *testing.T, s *store.Store, id, storage, path, key string) {
	t.Helper()
	testdb.Exec(t, s, `INSERT INTO transaction_attachments (id, user_id, transaction_id, storage, local_path, object_key, filename, mime_type, byte_size, created_at)
		VALUES ($1, 'u1', 'tx', $2, $3, $4, 'a.png', 'image/png', 1, 1)`, id, storage, path, key)
}

func audits(t *testing.T, s *store.Store) string {
	t.Helper()
	return testdb.One[string](t, s, `SELECT coalesce(string_agg(action || ' ' || role || ' ' || result || ' ' || metadata, E'\n' ORDER BY ctid), '')
		FROM data_operation_audit_log WHERE action LIKE '%_transaction_photos'`)
}

func TestOnlyAdminsRunBatches(t *testing.T) {
	a, s, _ := site(t, nil)
	for _, path := range []string{compress, encrypt} {
		for user, status := range map[string]int{"": 401, "u1": 403, "reader": 403} {
			if w := a.Do(user, "POST", path, nil); w.Code != status {
				t.Errorf("%s %q 得到 %d，應為 %d", path, user, w.Code, status)
			}
		}
	}
	a.Want("admin", "POST", compress, nil, 200, `{"scanned":0,"recompressed":0,"skipped":0,"failed":0,"bytesBefore":0,"bytesAfter":0,"errors":[]}`)
	a.Want("admin", "POST", encrypt, nil, 400, `{"error":"尚未設定 PHOTO_MASTER_KEY，無法加密照片","enabled":false,"scanned":0,"encrypted":0,"alreadyEncrypted":0,"skipped":0,"failed":0,"errors":[]}`)
	if got := audits(t, s); got != `compress_transaction_photos admin success {"rows":0,"skipped":0,"errors":0,"byteSize":0}` {
		t.Errorf("稽核 %s", got)
	}
}

func TestBatches(t *testing.T) {
	dir := t.TempDir()
	a, s, b := site(t, map[string]string{
		"PHOTO_MASTER_KEY": base64.StdEncoding.EncodeToString(bytes.Repeat([]byte{7}, 32)), "TRANSACTION_PHOTO_LOCAL_DIR": dir,
		"MEGA_S4_ACCESS_KEY_ID": "id", "MEGA_S4_SECRET_ACCESS_KEY": "secret", "MEGA_S4_BUCKET": "photos",
	})
	var plain bytes.Buffer
	if err := png.Encode(&plain, image.NewNRGBA(image.Rect(0, 0, 3000, 200))); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "one.png"), plain.Bytes(), 0o600); err != nil {
		t.Fatal(err)
	}
	attach(t, s, "local", "local", "one.png", "")
	attach(t, s, "cloud", "s3", "", "two")
	b.objects["two"] = plain.Bytes()

	a.Want("admin", "POST", encrypt, nil, 200, `{"enabled":true,"scanned":2,"encrypted":2,"alreadyEncrypted":0,"skipped":0,"failed":0,"errors":[]}`)
	file, err := os.ReadFile(filepath.Join(dir, "one.png"))
	if err != nil || !bytes.HasPrefix(file, []byte("APX1")) || !bytes.HasPrefix(b.objects["two"], []byte("APX1")) {
		t.Fatalf("照片沒有加密：%v", err)
	}
	a.Want("admin", "POST", encrypt, nil, 200, `{"enabled":true,"scanned":2,"encrypted":0,"alreadyEncrypted":2,"skipped":0,"failed":0,"errors":[]}`)
	if w := a.Do("admin", "POST", compress, nil); w.Code != 200 || !strings.HasPrefix(w.Body.String(), `{"scanned":1,"recompressed":`) || !strings.Contains(w.Body.String(), `"failed":0`) {
		t.Errorf("壓縮得到 %d %s", w.Code, w.Body)
	}
}

// 備份或還原進行中時不能動到照片，也不留稽核。放開之後就能執行。
func TestBatchesWaitForRestore(t *testing.T) {
	a, s, _ := site(t, nil)
	err := backup.From(a.Deps).WithRestoreLock(t.Context(), func(context.Context) error {
		a.Want("admin", "POST", compress, nil, 409, busy)
		a.Want("admin", "POST", encrypt, nil, 409, busy)
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	if got := audits(t, s); got != "" {
		t.Errorf("稽核 %s", got)
	}
	if w := a.Do("admin", "POST", compress, nil); w.Code != 200 {
		t.Errorf("放開鎖之後得到 %d %s", w.Code, w.Body)
	}
}

// S3 沒有設定時整批失敗，原因寫進回應與稽核。
func TestBatchFailure(t *testing.T) {
	a, s, _ := site(t, nil)
	attach(t, s, "cloud", "s3", "", "two")
	w := a.Do("admin", "POST", compress, nil)
	if w.Code != 500 || !strings.HasPrefix(w.Body.String(), `{"error":"`) {
		t.Fatalf("得到 %d %s", w.Code, w.Body)
	}
	if got := audits(t, s); !strings.HasPrefix(got, `compress_transaction_photos admin failed {"failure_reason":"`) {
		t.Errorf("稽核 %s", got)
	}
}
