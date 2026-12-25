package attachments

import (
	"cmp"
	"context"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"syscall"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/objectstore"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

const defaultMaxBytes = 10 << 20

// Status 對應 getTransactionPhotoStorageStatus 的回應。
type Status struct {
	Local struct {
		Configured bool   `json:"configured"`
		Directory  string `json:"directory"`
	} `json:"local"`
	S3                objectstore.Status `json:"s3"`
	MaxBytes          int64              `json:"maxBytes"`
	EncryptionEnabled bool               `json:"encryptionEnabled"`
}

// Status 對應 getTransactionPhotoStorageStatus。
func (s *Service) Status(ctx context.Context) (Status, error) {
	var out Status
	var err error
	out.Local.Configured = true
	if out.Local.Directory, err = s.root(); err != nil {
		return out, err
	}
	envPrefix, defaults := photoS3(s.d.Env)
	out.S3 = objectstore.GetStatus(s.d.Env, envPrefix, defaults)
	if _, out.MaxBytes, err = s.settings(ctx); err != nil {
		return out, err
	}
	key, err := s.wrappingKey(ctx)
	clear(key.Secret)
	out.EncryptionEnabled = key.Secret != nil
	return out, err
}

// settings 對應 getDefaultTransactionPhotoStorage 與 maxPhotoBytes。
func (s *Service) settings(ctx context.Context) (storage string, maxBytes int64, err error) {
	row, err := s.queries().AttachmentsSettings(ctx)
	if err != nil && !noRows(err) {
		return "", 0, err
	}
	storage, maxBytes = storageLocal, value(row.TransactionPhotoMaxBytes)
	if maxBytes <= 0 {
		maxBytes = defaultMaxBytes
	}
	if textx.Trim(value(row.TransactionPhotoStorage)) == storageS3 {
		envPrefix, defaults := photoS3(s.d.Env)
		if objectstore.GetStatus(s.d.Env, envPrefix, defaults).Configured {
			storage = storageS3
		}
	}
	return storage, maxBytes, nil
}

// photoS3 對應 photoS3EnvPrefix 與 photoS3Defaults。沒有另外設定照片的位置時，沿用 MEGA S4 的備份設定。
func photoS3(env config.Env) (envPrefix string, defaults objectstore.Defaults) {
	const folder = "assetpilot/transaction-photos"
	if env.Get("TRANSACTION_PHOTO_S3_ENDPOINT") != "" || env.Get("S3_ENDPOINT") != "" {
		return "TRANSACTION_PHOTO_S3", objectstore.Defaults{Prefix: cmp.Or(env.Get("TRANSACTION_PHOTO_S3_PREFIX"), folder)}
	}
	region := cmp.Or(env.Get("MEGA_S4_REGION"), "eu-central-1")
	defaults = objectstore.Defaults{
		Endpoint: cmp.Or(env.Get("MEGA_S4_ENDPOINT"), "https://s3."+region+".s4.mega.io"),
		Region:   region, Bucket: env.Get("MEGA_S4_BUCKET"), Prefix: folder,
	}
	return "MEGA_S4", defaults
}

func (s *Service) s3Config() (objectstore.Config, error) {
	envPrefix, defaults := photoS3(s.d.Env)
	return objectstore.GetConfig(s.d.Env, envPrefix, defaults)
}

// root 對應 uploadsRoot。沒有設定時放在執行目錄底下，所以 Go 和 Node 要在同一個目錄執行。
func (s *Service) root() (string, error) {
	return filepath.Abs(cmp.Or(s.d.Env.Get("TRANSACTION_PHOTO_LOCAL_DIR"), filepath.Join("uploads", "transaction-photos")))
}

var errOutside = errors.New("路徑超出允許範圍")

// photoPath 回傳相對路徑，目標不能是 root 本身。實際存取一律經由 os.Root，避免連結指向外面。
func photoPath(root string, segments ...string) (string, error) {
	target := root
	for _, segment := range segments {
		if filepath.IsAbs(segment) { // path.resolve 遇到絕對路徑會從頭開始
			target = segment
		} else {
			target = filepath.Join(target, segment)
		}
	}
	rel, err := filepath.Rel(root, target)
	if err != nil || rel == "." || !filepath.IsLocal(rel) {
		return "", errOutside
	}
	return rel, nil
}

// fileError 是讀寫照片檔案失敗的原因。文字會給使用者看，所以不含路徑；完整的原因在 cause，只寫進伺服器的紀錄。
type fileError struct {
	message string
	cause   error
}

func (e *fileError) Error() string { return e.message }
func (e *fileError) Unwrap() error { return e.cause }

func hidePath(err error) error {
	message := "讀寫照片的檔案失敗"
	switch {
	case err == nil:
		return nil
	case errors.Is(err, fs.ErrNotExist):
		message = "找不到照片的檔案"
	case errors.Is(err, fs.ErrPermission):
		message = "沒有權限存取照片的檔案"
	case errors.Is(err, syscall.ENOSPC):
		message = "伺服器的磁碟空間不足"
	}
	return &fileError{message, err}
}

// writeLocal 先寫到暫存檔再換名，中途失敗或當機都不會留下寫到一半的照片。
func writeLocal(root, name string, body []byte, replace bool) error {
	if !replace {
		if err := os.MkdirAll(root, 0o755); err != nil {
			return hidePath(err)
		}
	}
	dir, err := os.OpenRoot(root)
	if err != nil {
		return hidePath(err)
	}
	defer func() { _ = dir.Close() }()
	if replace {
		if _, err := dir.Stat(name); err != nil {
			return hidePath(err)
		}
	} else if err := dir.MkdirAll(filepath.Dir(name), 0o755); err != nil {
		return hidePath(err)
	}
	tmp := filepath.Join(filepath.Dir(name), ".upload-"+ids.New())
	f, err := dir.OpenFile(tmp, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0o600)
	if err != nil {
		return hidePath(err)
	}
	_, err = f.Write(body)
	// 寫完才改回 Node 寫檔的權限，備份程式用其他帳號執行時才讀得到。
	if err = errors.Join(err, f.Chmod(0o644), f.Close()); err == nil {
		err = dir.Rename(tmp, name)
	}
	if err != nil {
		return hidePath(errors.Join(err, dir.Remove(tmp)))
	}
	return nil
}

// save 加密後寫入 row.Storage 指定的位置，並填好 row 的儲存欄位。資料列由呼叫端新增。
func (s *Service) save(ctx context.Context, row *Row, body []byte) error {
	empty := ""
	row.LocalPath, row.ObjectKey, row.Bucket, row.Endpoint = &empty, &empty, &empty, &empty
	name := row.ID + "-" + safeName(row.Filename)
	stored, err := s.EncryptPhoto(ctx, row.UserID, body)
	if err != nil {
		return err
	}
	if row.Storage == storageS3 {
		cfg, err := s.s3Config()
		if err != nil {
			return err
		}
		key := objectstore.JoinKey(cfg.Prefix, row.UserID+"/"+row.TransactionID+"/"+name)
		// 逾時的時候物件可能已經寫入，先記下位置，失敗時才清得掉。
		row.ObjectKey, row.Bucket, row.Endpoint = &key, &cfg.Bucket, &cfg.Endpoint
		_, err = objectstore.From(s.d).Put(ctx, cfg, key, stored, row.MimeType)
		return err
	}
	root, err := s.root()
	if err != nil {
		return err
	}
	rel, err := photoPath(root, row.UserID, row.TransactionID, name)
	if err != nil {
		return err
	}
	path := filepath.ToSlash(rel)
	row.LocalPath = &path
	return writeLocal(root, rel, stored, false)
}

// safeName 對應同名函式。副檔名會先轉小寫再比對，所以 IMG.JPG 會變成 IMG.JPG.jpg，
// 要保持相同，Node 和 Go 才會產生一樣的路徑。
func safeName(name string) string {
	base := strings.TrimRight(name, "/")
	base = base[strings.LastIndexByte(base, '/')+1:]
	ext := ""
	if i := strings.LastIndexByte(base, '.'); i > 0 && base != ".." {
		ext = strings.Map(func(r rune) rune {
			if r == '.' || 'a' <= r && r <= 'z' || '0' <= r && r <= '9' {
				return r
			}
			return -1
		}, strings.ToLower(base[i:]))
	}
	base = objectstore.SafeName(strings.TrimSuffix(base, ext))
	return cmp.Or(base[:min(len(base), 80)], "photo") + cmp.Or(ext, ".jpg")
}

func (s *Service) removeLocal(path string, all bool) error {
	root, err := s.root()
	if err != nil {
		return err
	}
	rel, err := photoPath(root, path)
	if err != nil {
		return err
	}
	dir, err := os.OpenRoot(root)
	if err == nil {
		defer func() { _ = dir.Close() }()
		if all {
			err = dir.RemoveAll(rel)
		} else {
			err = dir.Remove(rel)
		}
	}
	if errors.Is(err, fs.ErrNotExist) {
		return nil
	}
	return hidePath(err)
}

// remove 刪除一個實體檔，刪不掉由呼叫端記錄。
func (s *Service) remove(ctx context.Context, row Row) error {
	switch {
	case row.Storage == storageLocal && row.localPath() != "":
		return s.removeLocal(row.localPath(), false)
	case row.Storage == storageS3 && row.objectKey() != "":
		cfg, err := s.s3Config()
		if err != nil {
			return err
		}
		return objectstore.From(s.d).Delete(ctx, cfg, row.objectKey())
	}
	return nil
}

func (s *Service) logRemove(row Row, err error) {
	// objectstore 的錯誤文字不含原因，要另外記下來才查得出連不上的理由。
	s.d.Log.Warn("附件的實體檔刪除失敗", "event", "attachment_remove_failed",
		"attachmentId", row.ID, "storage", row.Storage, "err", err, "cause", errors.Unwrap(err))
}

// RemoveFiles 刪除已經從資料庫移除的附件實體檔，交易成功後才能呼叫。
// 刪不掉只寫紀錄；使用者中途離開也會做完。
func (s *Service) RemoveFiles(ctx context.Context, rows []Row) {
	ctx = context.WithoutCancel(ctx)
	for _, row := range rows {
		if err := s.remove(ctx, row); err != nil {
			s.logRemove(row, err)
		}
	}
}

// Purged 對應 purgeUserPhotoFiles 的結果。
type Purged struct {
	Scanned      int `json:"scanned"`
	S3Deleted    int `json:"s3Deleted"`
	LocalDeleted int `json:"localDeleted"`
	Failed       int `json:"failed"`
	// S3Failed 是留在 S3 沒有刪掉的張數，S3Prefix 是它們的物件鍵開頭，有好幾個時用逗號分開。
	// 資料列已經刪除，之後只能靠這個位置找到檔案。內容只有設定的資料夾與使用者的識別碼。
	S3Failed int    `json:"-"`
	S3Prefix string `json:"-"`
}

// 儲存服務短暫連不上時，隔一下再試。連續失敗幾次就先停，不讓每一張都等到逾時。
var purgeWaits = [...]time.Duration{time.Second, 3 * time.Second}

const (
	purgeGiveUp  = 3
	purgeTimeout = 10 * time.Second
)

// PurgeUserFiles 對應 purgeUserPhotoFiles，連同這個使用者的本機資料夾一起刪除。
// 和 Node 不同，要等帳號的資料列刪除成功才呼叫，rows 用 ForUser 事先讀好。
//
// S3 刪不掉的會再試兩次，仍然失敗就在結果裡回報位置，由呼叫端留下紀錄。
func (s *Service) PurgeUserFiles(ctx context.Context, userID string, rows []Row) Purged {
	ctx = context.WithoutCancel(ctx)
	out := Purged{Scanned: len(rows)}
	var remote []Row
	for _, row := range rows {
		if row.Storage == storageS3 && row.objectKey() != "" {
			remote = append(remote, row)
			continue
		}
		if err := s.remove(ctx, row); err != nil {
			s.logRemove(row, err)
			out.Failed++
		} else if row.Storage == storageLocal && row.localPath() != "" {
			out.LocalDeleted++
		}
	}
	left := s.purgeRemote(ctx, remote)
	for _, wait := range purgeWaits {
		if len(left) == 0 {
			break
		}
		time.Sleep(wait)
		left = s.purgeRemote(ctx, left)
	}
	out.S3Deleted, out.S3Failed, out.Failed = len(remote)-len(left), len(left), out.Failed+len(left)
	out.S3Prefix = prefixes(left, userID)
	if err := s.removeLocal(userID, true); err != nil {
		s.d.Log.Warn("使用者的照片資料夾刪除失敗", "event", "attachment_purge_failed", "userId", userID, "err", err)
	}
	return out
}

// purgeRemote 刪除 S3 上的照片，回傳沒有刪掉的。
func (s *Service) purgeRemote(ctx context.Context, rows []Row) (left []Row) {
	failures := 0
	for i, row := range rows {
		if failures == purgeGiveUp {
			return append(left, rows[i:]...)
		}
		attempt, cancel := context.WithTimeout(ctx, purgeTimeout)
		err := s.remove(attempt, row)
		cancel()
		if err != nil {
			s.logRemove(row, err)
			left = append(left, row)
			failures++
			continue
		}
		failures = 0
	}
	return left
}

// prefixes 取出物件鍵到使用者資料夾為止的部分。
func prefixes(rows []Row, userID string) string {
	var out []string
	for _, row := range rows {
		key := row.objectKey()
		folder := key[:strings.LastIndexByte(key, '/')+1]
		if i := strings.Index("/"+key, "/"+userID+"/"); i >= 0 {
			folder = key[:i+len(userID)+1]
		}
		if !slices.Contains(out, folder) {
			out = append(out, folder)
		}
	}
	return strings.Join(out, ",")
}

// File 是解密後的附件。
type File struct {
	Body     []byte
	MimeType string
	Filename string
}

// Read 對應 readTransactionAttachment。
func (s *Service) Read(ctx context.Context, row Row) (File, error) {
	stored, err := s.ReadStored(ctx, row, false)
	if err != nil {
		return File{}, err
	}
	body, err := s.DecryptPhoto(ctx, row.UserID, stored.Body)
	return File{Body: body, MimeType: stored.MimeType, Filename: cmp.Or(row.Filename, "photo")}, err
}

// Location 是物件實際讀取的位置。
type Location struct{ Bucket, Endpoint string }

// Stored 是還沒解密的原始內容。Location 只有放在 S3 的附件才有。
type Stored struct {
	Body     []byte
	MimeType string
	Location *Location
}

// ReadStored 對應 readStoredTransactionAttachment。本機存取一律限制在照片資料夾。
// verifySource 為 true 時，另外檢查實際路徑或確認 S3 設定和上傳時相同。
//
// 檔案不存在時，本機用 errors.Is(err, fs.ErrNotExist) 判斷，S3 用 *objectstore.ReadError 的 404。
func (s *Service) ReadStored(ctx context.Context, row Row, verifySource bool) (Stored, error) {
	const unknown = "application/octet-stream"
	switch row.Storage {
	case storageLocal:
		body, err := s.readLocal(row, verifySource)
		return Stored{Body: body, MimeType: cmp.Or(row.MimeType, unknown)}, err
	case storageS3:
		cfg, err := s.s3Config()
		if err != nil {
			return Stored{}, err
		}
		bucket, endpoint := value(row.Bucket), value(row.Endpoint)
		same := endpoint == "" || strings.TrimSuffix(endpoint, "/") == cfg.Endpoint ||
			objectstore.IsMegaEndpoint(endpoint) && objectstore.IsMegaEndpoint(cfg.Endpoint)
		if verifySource && (bucket != "" && bucket != cfg.Bucket || !same) {
			return Stored{}, errors.New("照片儲存位置和目前設定不一致")
		}
		object, err := objectstore.From(s.d).Get(ctx, cfg, row.objectKey())
		return Stored{
			Body: object.Body, MimeType: cmp.Or(row.MimeType, object.ContentType, unknown),
			Location: &Location{Bucket: cfg.Bucket, Endpoint: cfg.Endpoint},
		}, err
	}
	return Stored{}, errStorage
}

func (s *Service) readLocal(row Row, verifySource bool) ([]byte, error) {
	root, err := s.root()
	if err != nil {
		return nil, err
	}
	rel, err := photoPath(root, row.localPath())
	if err != nil {
		return nil, err
	}
	if verifySource {
		realRoot, err := filepath.EvalSymlinks(root)
		if err != nil {
			return nil, hidePath(err)
		}
		source, err := filepath.EvalSymlinks(filepath.Join(root, rel))
		if err != nil {
			return nil, hidePath(err)
		}
		if rel, err = photoPath(realRoot, source); err != nil {
			return nil, err
		}
	}
	dir, err := os.OpenRoot(root)
	if err != nil {
		return nil, hidePath(fmt.Errorf("%s: %w", filepath.Join(root, rel), err))
	}
	defer func() { _ = dir.Close() }()
	body, err := dir.ReadFile(rel)
	if err != nil {
		return nil, hidePath(fmt.Errorf("%s: %w", filepath.Join(root, rel), err))
	}
	return body, nil
}
