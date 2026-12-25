package attachments

import (
	"context"
	"errors"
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

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/objectstore"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func walkFiles(root string, out *[]string) fs.WalkDirFunc {
	return func(path string, d fs.DirEntry, err error) error {
		if err != nil {
			if path == root { // 還沒有存過照片
				return nil
			}
			return err
		}
		if !d.IsDir() {
			rel, _ := filepath.Rel(root, path)
			*out = append(*out, filepath.ToSlash(rel))
		}
		return nil
	}
}

// setupKeys 回傳使用另一組環境變數、同一個資料庫的 Service。
func setupKeys(st *site, env vars) *Service {
	return From(&core.Deps{Env: config.FromMap(env), Store: st.Store, Log: st.Log, Now: st.Now, HTTP: st.HTTP, Keys: st.Keys})
}

// refuse 讓資料表的指定操作一律失敗。
func refuse(t *testing.T, s *store.Store, table, operation string) (restore func()) {
	t.Helper()
	testdb.Exec(t, s, `CREATE OR REPLACE FUNCTION refuse() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN RAISE EXCEPTION ''不可以''; END'`)
	testdb.Exec(t, s, "CREATE TRIGGER refuse BEFORE "+operation+" ON "+table+" FOR EACH ROW EXECUTE FUNCTION refuse()")
	return func() { testdb.Exec(t, s, "DROP TRIGGER refuse ON "+table) }
}

func useS3(t *testing.T, s *store.Store) {
	t.Helper()
	testdb.Exec(t, s, "UPDATE system_settings SET transaction_photo_storage = 's3' WHERE id = 1")
}

// 資料庫失敗時，上傳要清掉檔案，刪除則要留著檔案。
func TestDatabaseFailure(t *testing.T) {
	for _, storage := range []string{storageLocal, storageS3} {
		t.Run(storage, func(t *testing.T) {
			st := setup(t, testdb.New(t), nil)
			stored := func() int { return len(st.files()) + len(st.bucket.objects) }
			if storage == storageS3 {
				useS3(t, st.Store)
			}
			restore := refuse(t, st.Store, "transaction_attachments", "INSERT")
			if w := st.upload(photo{name: "a.png", body: png1x1}); w.Code != 500 || strings.Contains(w.Body.String(), "不可以") || stored() != 0 {
				t.Error("失敗的上傳留下了檔案或帶出資料庫錯誤", w.Code, w.Body, st.files(), st.bucket.objects)
			}
			restore()
			if w := st.upload(photo{name: "a.png", body: png1x1}); w.Code != 201 || stored() != 1 {
				t.Fatal(w.Code, w.Body)
			}
			id := testdb.One[string](t, st.Store, "SELECT id FROM transaction_attachments")
			restore = refuse(t, st.Store, "transaction_attachments", "DELETE")
			if w := st.do("DELETE", "u1", "tx/attachments/"+id, "", nil); w.Code != 500 || stored() != 1 {
				t.Error("資料庫刪除失敗時不能刪檔案", w.Code)
			}
			restore()
			if w := st.do("DELETE", "u1", "tx/attachments/"+id, "", nil); w.Code != 200 || stored() != 0 {
				t.Error(w.Code, st.files())
			}
		})
	}
}

// 實體檔刪不掉時仍算刪除成功，只留紀錄。
func TestStorageFailure(t *testing.T) {
	st := setup(t, testdb.New(t), nil)
	useS3(t, st.Store)
	if w := st.upload(photo{name: "a.png", body: png1x1}); w.Code != 201 {
		t.Fatal(w.Body)
	}
	id := testdb.One[string](t, st.Store, "SELECT id FROM transaction_attachments")
	st.bucket.before = func(*http.Request) error { return errors.New("連不上儲存服務") }
	if w := st.do("DELETE", "u1", "tx/attachments/"+id, "", nil); w.Code != 200 || st.count("transaction_attachments") != 0 {
		t.Error(w.Code, w.Body)
	}
	if !strings.Contains(st.log.String(), "attachment_remove_failed") || !strings.Contains(st.log.String(), "連不上儲存服務") {
		t.Error("沒有記下原因", st.log)
	}
	if w := st.upload(photo{name: "a.png", body: png1x1}); w.Code != 500 || w.Body.String() != `{"error":"fetch failed"}` || st.count("transaction_attachments") != 0 {
		t.Error(w.Code, w.Body)
	}
}

func TestRestoreFromBundle(t *testing.T) {
	st := setup(t, testdb.New(t), nil)
	service := st.service()
	row := Row{ID: ids.New(), UserID: "別人", TransactionID: ids.New(), Storage: "s3", MimeType: "image/svg+xml", CreatedAt: 42}
	for _, bad := range []Row{{}, {ID: "../x", TransactionID: row.TransactionID}, {ID: row.ID, TransactionID: "../../u2/" + row.ID}, {ID: strings.ToUpper("a") + row.ID[1:], TransactionID: row.TransactionID}} {
		if err := service.RestoreFromBundle(t.Context(), "u1", bad, []byte(png1x1)); err == nil {
			t.Errorf("%+v 應該拒絕", bad)
		}
	}
	if err := service.RestoreFromBundle(t.Context(), "u1", row, []byte("<svg/>")); err == nil {
		t.Error("內容不是圖片應該拒絕")
	}
	testdb.Exec(t, st.Store, "INSERT INTO transactions (id, user_id, type, amount, date) VALUES ($1, 'u1', 'expense', 1, '2026-01-01')", row.TransactionID)
	// 20 個請求同時還原同一份備份，輸的一方不能刪掉贏家的檔案。
	var failed [testdb.Workers]error
	testdb.Together(testdb.Workers, func(i int) { failed[i] = service.RestoreFromBundle(t.Context(), "u1", row, []byte(png1x1)) })
	won := 0
	for _, err := range failed {
		if err == nil {
			won++
		} else if !store.IsUnique(err) {
			t.Error(err)
		}
	}
	saved, err := ForUser(t.Context(), st.Store.Pool, "u1")
	if err != nil || won != 1 || len(saved) != 1 || saved[0].Filename != "photo.jpg" || saved[0].MimeType != "image/png" || saved[0].CreatedAt != 42 || saved[0].Storage != "local" {
		t.Fatalf("%d %+v %v", won, saved, err)
	}
	if file, err := service.Read(t.Context(), saved[0]); err != nil || string(file.Body) != png1x1 || len(st.files()) != 1 {
		t.Error(err, st.files())
	}
}

func TestLocalPhotoOperationsStayUnderRoot(t *testing.T) {
	root, outside := t.TempDir(), t.TempDir()
	s := From(&core.Deps{Env: config.FromMap(vars{"TRANSACTION_PHOTO_LOCAL_DIR": root}), Keys: keyring.Static{}})
	if err := os.Symlink(outside, filepath.Join(root, "u1")); err != nil {
		t.Fatal(err)
	}
	path := "u1/photo.png"
	original := filepath.Join(outside, "photo.png")
	if err := os.WriteFile(original, []byte("original"), 0o600); err != nil {
		t.Fatal(err)
	}
	row := Row{Storage: storageLocal, LocalPath: &path, UserID: "u1", TransactionID: "tx", ID: "a", Filename: "photo.png"}
	if file, err := s.Read(t.Context(), row); err == nil || len(file.Body) != 0 || strings.Contains(err.Error(), outside) {
		t.Errorf("一般讀取不應讀出資料夾外的檔案或顯示路徑：%v", err)
	}
	if err := s.overwriteLocal(row, []byte("changed")); err == nil {
		t.Error("批次加密不應覆寫資料夾外的檔案")
	}
	if err := s.remove(t.Context(), row); err == nil {
		t.Error("不應刪除資料夾外的檔案")
	}
	if err := s.save(t.Context(), &row, []byte(png1x1)); err == nil {
		t.Error("不應在資料夾外新增檔案")
	}
	if b, err := os.ReadFile(original); err != nil || string(b) != "original" {
		t.Errorf("原檔有變動：%v", err)
	}
	if entries, err := os.ReadDir(outside); err != nil || len(entries) != 1 {
		t.Errorf("不應留下其他資料夾或暫存檔：%v %v", entries, err)
	}
	row.UserID = "u2"
	if err := s.save(t.Context(), &row, []byte(png1x1)); err != nil {
		t.Fatal(err)
	}
	if err := s.overwriteLocal(row, []byte("updated")); err != nil {
		t.Fatal(err)
	}
	if file, err := s.Read(t.Context(), row); err != nil || string(file.Body) != "updated" {
		t.Errorf("資料夾內的照片應可讀寫：%v", err)
	}
	if err := s.remove(t.Context(), row); err != nil {
		t.Fatal(err)
	}
	if _, err := s.Read(t.Context(), row); !errors.Is(err, fs.ErrNotExist) {
		t.Errorf("刪除後應找不到檔案：%v", err)
	}
}

func TestReadStoredVerifiesSource(t *testing.T) {
	st := setup(t, testdb.New(t), nil)
	outside := filepath.Join(t.TempDir(), "outside")
	if err := errors.Join(os.MkdirAll(filepath.Join(st.dir, "u1"), 0o755), os.WriteFile(outside, []byte("secret"), 0o600), os.Symlink(outside, filepath.Join(st.dir, "u1", "link"))); err != nil {
		t.Fatal(err)
	}
	link, gone, bucketName, endpoint := "u1/link", "u1/gone", "photos", "https://s3.ca-west-1.megas4.com/"
	if _, err := st.service().ReadStored(t.Context(), Row{Storage: "local", LocalPath: &link}, true); !errors.Is(err, errOutside) {
		t.Error("捷徑離開了照片資料夾", err)
	}
	for _, verify := range []bool{false, true} {
		if _, err := st.service().ReadStored(t.Context(), Row{Storage: "local", LocalPath: &gone}, verify); !errors.Is(err, fs.ErrNotExist) {
			t.Error(err)
		}
		_, err := st.service().ReadStored(t.Context(), Row{Storage: "s3", ObjectKey: &gone}, verify)
		var missing *objectstore.ReadError
		if !errors.As(err, &missing) || missing.Status != 404 {
			t.Error(err)
		}
	}
	st.bucket.objects["k"] = []byte("x")
	key, other, elsewhere := "k", "other", "https://s3.example.com"
	got, err := st.service().ReadStored(t.Context(), Row{Storage: "s3", ObjectKey: &key, Bucket: &bucketName, Endpoint: &endpoint}, true)
	if err != nil || got.MimeType != "application/octet-stream" || *got.Location != (Location{"photos", "https://s3.eu-central-1.s4.mega.io"}) {
		t.Error("MEGA 的新舊網址視為同一個位置", got, err)
	}
	for _, row := range []Row{{Storage: "s3", ObjectKey: &key, Bucket: &other}, {Storage: "s3", ObjectKey: &key, Endpoint: &elsewhere}} {
		if _, err := st.service().ReadStored(t.Context(), row, true); err == nil || err.Error() != "照片儲存位置和目前設定不一致" {
			t.Error(err)
		}
		if _, err := st.service().ReadStored(t.Context(), row, false); err != nil {
			t.Error(err)
		}
	}
}

func TestPurgeUserFiles(t *testing.T) {
	st := setup(t, testdb.New(t), nil)
	st.upload(photo{name: "a.png", body: png1x1})
	useS3(t, st.Store)
	st.upload(photo{name: "b.png", body: png1x1})
	if err := errors.Join(os.WriteFile(filepath.Join(st.dir, "u1", "leftover"), nil, 0o600), os.MkdirAll(filepath.Join(st.dir, "u2"), 0o755), os.WriteFile(filepath.Join(st.dir, "u2", "keep"), nil, 0o600)); err != nil {
		t.Fatal(err)
	}
	rows, err := ForUser(t.Context(), st.Store.Pool, "u1")
	if err != nil {
		t.Fatal(err)
	}
	outside := "../x"
	rows = append(rows, Row{ID: "bad", Storage: "local", LocalPath: &outside})
	if got := st.service().PurgeUserFiles(t.Context(), "u1", rows); got != (Purged{Scanned: 3, S3Deleted: 1, LocalDeleted: 1, Failed: 1}) {
		t.Errorf("%+v", got)
	}
	st.service().PurgeUserFiles(t.Context(), "", nil) // 空的 ID 不能刪掉整個資料夾
	st.service().PurgeUserFiles(t.Context(), "..", nil)
	if files := st.files(); !slices.Equal(files, []string{"u2/keep"}) || len(st.bucket.objects) != 0 {
		t.Error(files, st.bucket.objects)
	}
}

func TestEncryptExisting(t *testing.T) {
	st := setup(t, testdb.New(t), nil)
	st.upload(photo{name: "a.png", body: png1x1 + "a"})
	useS3(t, st.Store)
	st.upload(photo{name: "b.png", body: png1x1 + "b"}, photo{name: "c.png", body: png1x1 + "c"})
	if got, err := st.service().EncryptExisting(t.Context()); err != nil || got.Enabled || got.Scanned != 0 {
		t.Errorf("沒有金鑰時不該處理：%+v %v", got, err)
	}
	testdb.Exec(t, st.Store, `INSERT INTO transaction_attachments (id, user_id, transaction_id, storage, local_path, filename, mime_type, created_at)
		VALUES ('empty', 'u1', 'tx', 'local', '', 'x', 'image/png', 1), ('gone', 'u1', 'tx', 'local', 'u1/gone', 'x', 'image/png', 1)`)
	sealed := setupKeys(st, vars{"PHOTO_MASTER_KEY": masterKey(), "TRANSACTION_PHOTO_LOCAL_DIR": st.dir,
		"MEGA_S4_ACCESS_KEY_ID": "id", "MEGA_S4_SECRET_ACCESS_KEY": "secret", "MEGA_S4_BUCKET": "photos"})
	// 寫回 c.png 之前，附件剛好被刪除。寫入會把檔案放回去，所以要再清一次。
	st.bucket.before = func(r *http.Request) error {
		if r.Method == http.MethodPut && strings.HasSuffix(r.URL.Path, "c.png") {
			testdb.Exec(t, st.Store, "DELETE FROM transaction_attachments WHERE filename = 'c.png'")
		}
		return nil
	}
	got, err := sealed.EncryptExisting(t.Context())
	if err != nil || !got.Enabled || got.Scanned != 5 || got.Encrypted != 3 || got.Skipped != 1 || got.Failed != 1 || got.Errors[0].ID != "gone" {
		t.Errorf("%+v %v", got, err)
	}
	if len(st.bucket.objects) != 1 {
		t.Error("附件已刪除，物件卻還在")
	}
	if got, err = sealed.EncryptExisting(t.Context()); err != nil || got.Encrypted != 0 || got.AlreadyEncrypted != 2 {
		t.Errorf("%+v %v", got, err)
	}
	rows, err := List(t.Context(), st.Store.Pool, "u1", "tx")
	if err != nil {
		t.Fatal(err)
	}
	for _, row := range rows {
		if row.ID == "empty" || row.ID == "gone" {
			continue
		}
		raw, err := sealed.ReadStored(t.Context(), row, true)
		if err != nil || !keyring.IsEncryptedPhoto(raw.Body) {
			t.Error("沒有加密", err)
		}
		if file, err := sealed.Read(t.Context(), row); err != nil || string(file.Body) != png1x1+row.Filename[:1] {
			t.Error(file, err)
		}
	}
}

// 壓縮途中附件被刪除，或資料庫更新失敗。
func TestCompressInterrupted(t *testing.T) {
	st := setup(t, testdb.New(t), nil)
	big := pngPhoto(t)
	for _, id := range []string{"deleted", "refused"} {
		st.bucket.objects[id] = big
		testdb.Exec(t, st.Store, `INSERT INTO transaction_attachments (id, user_id, transaction_id, storage, object_key, filename, mime_type, byte_size, created_at)
			VALUES ($1, 'u1', 'tx', 's3', $1, 'a', 'image/png', 1, 1)`, id)
	}
	st.bucket.before = func(r *http.Request) error {
		if r.Method == http.MethodPut && strings.Contains(r.URL.Path, "/deleted-") {
			testdb.Exec(t, st.Store, "DELETE FROM transaction_attachments WHERE id = 'deleted'")
		}
		return nil
	}
	refuse(t, st.Store, "transaction_attachments", "UPDATE")
	got, err := st.service().CompressExisting(t.Context())
	if err != nil || got.Scanned != 2 || got.Skipped != 1 || got.Failed != 1 || got.Recompressed != 0 {
		t.Errorf("%+v %v", got, err)
	}
	delete(st.bucket.objects, "deleted") // 原檔由刪除附件的那個請求負責
	if string(st.bucket.objects["refused"]) != string(big) || len(st.bucket.objects) != 1 {
		t.Error("資料庫沒有更新，應該只剩原本的照片", slices.Collect(maps.Keys(st.bucket.objects)))
	}
}

// deleteTransaction 是 12 號刪除交易的步驟：同一把鎖、先刪附件再刪交易，成功後才刪檔案。
func deleteTransaction(ctx context.Context, st *site, id string) error {
	var removed []Row
	err := st.Store.InTx(ctx, func(tx pgx.Tx) (err error) {
		if err = store.LockOwner(ctx, tx, "transactions", "u1"); err != nil {
			return err
		}
		if removed, err = DeleteForTransactions(ctx, tx, "u1", []string{id}); err != nil {
			return err
		}
		_, err = tx.Exec(ctx, "DELETE FROM transactions WHERE id = $1", id)
		return err
	})
	if err == nil {
		st.service().RemoveFiles(ctx, removed)
	}
	return err
}

// 上傳照片的同時刪除交易，不能留下找不到交易的附件和檔案。
func TestUploadWhileDeleting(t *testing.T) {
	testdb.LockCases(t, []string{"transaction_attachments", "transactions"}, func(t *testing.T, s *store.Store, locked bool) {
		st := setup(t, s, nil)
		contentType, body := form(photo{name: "a.png", body: png1x1})
		name := func(i int) string { return "tx" + string(rune('a'+i/2)) }
		for i := 0; i < testdb.Workers; i += 2 {
			transaction(t, s, name(i))
		}
		h := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if r.Method == http.MethodPost {
				st.h.ServeHTTP(w, r)
			} else if err := deleteTransaction(r.Context(), st, r.URL.Query().Get("id")); err != nil {
				t.Error(err)
			}
		})
		responses := testdb.Contend(t, s, h, func(i int) *http.Request {
			if i%2 == 0 {
				return request("POST", "u1", name(i)+"/attachments", contentType, body)
			}
			return request("DELETE", "u1", "?id="+name(i), "", nil)
		})
		for i := 0; i < testdb.Workers; i += 2 {
			if code := responses[i].Code; code != 201 && code != 404 {
				t.Errorf("上傳回應 %d %s", code, responses[i].Body)
			}
		}
		orphans := st.count("transaction_attachments a WHERE NOT EXISTS (SELECT 1 FROM transactions t WHERE t.id = a.transaction_id)")
		if !locked {
			if orphans == 0 {
				t.Error("對照組沒有出現孤兒附件，這個測試抓不到問題")
			}
			return
		}
		if orphans != 0 || len(st.files()) != 0 {
			t.Errorf("留下 %d 個孤兒附件，檔案 %v", orphans, st.files())
		}
	})
}

// 刪除是單一句 DELETE ... RETURNING，不上鎖也只會有一個請求拿到資料列，所以沒有對照組。
func TestConcurrentDelete(t *testing.T) {
	s := testdb.NewSize(t, testdb.Workers)
	st := setup(t, s, nil)
	st.upload(photo{name: "a.png", body: png1x1})
	id := testdb.One[string](t, s, "SELECT id FROM transaction_attachments")
	testdb.Warm(t, s, testdb.Workers)
	got := testdb.Statuses(testdb.Contend(t, s, st.h, func(int) *http.Request { return request("DELETE", "u1", "tx/attachments/"+id, "", nil) }))
	if got[200] != 1 || got[404] != testdb.Workers-1 || st.count("data_operation_audit_log WHERE action = 'delete_transaction_photo'") != 1 {
		t.Error(got)
	}
}

// 新使用者同時上傳 20 張，只能產生一把金鑰，而且每一張都要解得開。
func TestConcurrentFirstUpload(t *testing.T) {
	s := testdb.NewSize(t, testdb.Workers)
	st := setup(t, s, vars{"PHOTO_MASTER_KEY": masterKey()})
	testdb.SlowWrites(t, s, "user_photo_keys")
	testdb.Warm(t, s, testdb.Workers)
	contentType, body := form(photo{name: "a.png", body: png1x1})
	got := testdb.Statuses(testdb.Contend(t, s, st.h, func(int) *http.Request { return request("POST", "u1", "tx/attachments", contentType, body) }))
	rows, err := ForUser(t.Context(), s.Pool, "u1")
	if err != nil || got[201] != testdb.Workers || len(rows) != testdb.Workers || st.count("user_photo_keys") != 1 {
		t.Fatal(got, len(rows), err)
	}
	for _, row := range rows {
		if file, err := st.service().Read(t.Context(), row); err != nil || string(file.Body) != png1x1 {
			t.Error("解不開", err)
		}
	}
}

// staleRing 第一次回傳輪替前的金鑰，之後才是新的。
type staleRing struct {
	keyring.Static
	calls int
}

func (r *staleRing) Active(ctx context.Context, p keyring.Purpose) (keyring.Key, bool, error) {
	r.calls++
	if r.calls == 1 {
		return r.ByIDKey("k_old"), true, nil
	}
	return r.Static.Active(ctx, p)
}

func (r *staleRing) ByIDKey(kid string) keyring.Key {
	key, _ := r.ByID(context.Background(), keyring.PurposePhoto, kid)
	return key
}

// 建立 DEK 時剛好輪替金鑰，不能用退役中的金鑰包裝，否則輪替完成後就解不開。
func TestKeyRotatesWhileCreatingDEK(t *testing.T) {
	st := setup(t, testdb.New(t), nil)
	testdb.Exec(t, st.Store, "UPDATE keyring_control SET enabled = 1")
	testdb.Exec(t, st.Store, `INSERT INTO keyring_keys (kid, purpose, wrapped_key, wrap_iv, wrap_tag, status, accept_legacy, created_at) VALUES ('k_new', 'photo', '', '', '', 'active', 0, 1)`)
	ring := &staleRing{Static: keyring.Static{Keys: map[keyring.Purpose][]keyring.Key{keyring.PurposePhoto: {{KID: "k_new", Secret: keyring.NewDEK()}, {KID: "k_old", Secret: keyring.NewDEK()}}}}}
	st.Keys = ring
	// 輪替途中持有同一把鎖，建立 DEK 要等它結束。
	tx, err := st.Store.Pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	if _, err := tx.Exec(t.Context(), "SELECT pg_advisory_xact_lock(hashtext('assetpilot:keyring:rotation-operations'))"); err != nil {
		t.Fatal(err)
	}
	done := make(chan error, 1)
	var sealed []byte
	go func() {
		var err error
		sealed, err = st.service().EncryptPhoto(t.Context(), "u1", []byte("photo"))
		done <- err
	}()
	select {
	case err := <-done:
		t.Fatal("沒有等待輪替的鎖", err)
	case <-time.After(200 * time.Millisecond):
	}
	if err := tx.Rollback(t.Context()); err != nil {
		t.Fatal(err)
	}
	if err := <-done; err != nil {
		t.Fatal(err)
	}
	if kid := testdb.One[string](t, st.Store, "SELECT key_id FROM user_photo_keys"); kid != "k_new" || ring.calls != 2 {
		t.Error(kid, ring.calls)
	}
	if plain, err := st.service().DecryptPhoto(t.Context(), "u1", sealed); err != nil || string(plain) != "photo" {
		t.Error(plain, err)
	}
}
