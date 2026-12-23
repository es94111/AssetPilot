// Package attachments 管理交易附件與照片加密，對應 lib/transactionAttachments.ts 與 lib/photoCrypto.ts。
//
// 刪除一定是資料庫先成功，才刪實體檔。刪除交易時在同一個資料庫交易裡刪附件：
//
//	var removed []attachments.Row
//	err := d.Store.InTx(ctx, func(tx pgx.Tx) (err error) {
//		... LockOwner(ctx, tx, "transactions", ownerID)
//		removed, err = attachments.DeleteForTransactions(ctx, tx, ownerID, txIDs)
//		... 刪除交易
//	})
//	if err == nil {
//		attachments.From(d).RemoveFiles(ctx, removed)
//	}
//
// 新增附件時會在 "transactions" 鎖內確認交易還在。刪除交易的程式要拿同一把鎖，才不會留下孤兒附件。
package attachments

import (
	"context"
	"errors"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/keyring"
)

var errPending = errors.New("尚未完成")

// Row 對應 TransactionAttachmentRow。JSON 欄位名稱和完整備份的 transaction_attachments.json 相同。
// 可以和 dbq.TransactionAttachment 直接互相轉換。
type Row struct {
	ID            string  `json:"id"`
	UserID        string  `json:"user_id"`
	TransactionID string  `json:"transaction_id"`
	Storage       string  `json:"storage"` // local 或 s3
	LocalPath     *string `json:"local_path"`
	ObjectKey     *string `json:"object_key"`
	Bucket        *string `json:"bucket"`
	Endpoint      *string `json:"endpoint"`
	Filename      string  `json:"filename"`
	MimeType      string  `json:"mime_type"`
	ByteSize      *int64  `json:"byte_size"`
	CreatedAt     int64   `json:"created_at"`
}

// Item 是 API 回應裡的一個附件。
type Item struct {
	ID        string `json:"id"`
	Filename  string `json:"filename"`
	MimeType  string `json:"mimeType"`
	ByteSize  int64  `json:"byteSize"`
	Storage   string `json:"storage"`
	CreatedAt int64  `json:"createdAt"`
	URL       string `json:"url"`
}

// List 對應 listTransactionAttachments。db 可以是連線池或交易。
func List(ctx context.Context, db dbq.DBTX, userID, txID string) ([]Row, error) {
	return nil, errPending
}

// Items 把 List 的結果轉成回應格式，附件清單與交易明細共用。ledgerID 是 id.Ledger.ID。
func Items(rows []Row, ledgerID string) []Item { return nil }

// ForUser 讀取這個使用者的所有附件。刪除帳號時在交易內先讀，成功後交給 PurgeUserFiles。
func ForUser(ctx context.Context, db dbq.DBTX, userID string) ([]Row, error) {
	return nil, errPending
}

// DeleteForTransactions 對應 deleteTransactionAttachments 的資料庫部分，用法見套件說明。
func DeleteForTransactions(ctx context.Context, tx dbq.DBTX, userID string, txIDs []string) ([]Row, error) {
	return nil, errPending
}

// Service 由 From 取得，讀寫實體檔與照片金鑰。
type Service struct{ d *core.Deps }

// From 回傳整個程式共用的 Service。
func From(d *core.Deps) *Service {
	return core.Shared(d, func(d *core.Deps) *Service { return &Service{d: d} })
}

// RemoveFiles 刪除已經從資料庫移除的附件實體檔，交易成功後才能呼叫。
// 刪不掉只寫紀錄；使用者中途離開也會做完。
func (s *Service) RemoveFiles(ctx context.Context, rows []Row) {}

// Delete 對應 deleteTransactionAttachment，附件不存在時回傳 false。自己開交易，不能在交易裡呼叫。
func (s *Service) Delete(ctx context.Context, userID, txID, attachmentID string) (bool, error) {
	return false, errPending
}

// Purged 對應 purgeUserPhotoFiles 的結果。
type Purged struct {
	Scanned      int `json:"scanned"`
	S3Deleted    int `json:"s3Deleted"`
	LocalDeleted int `json:"localDeleted"`
	Failed       int `json:"failed"`
}

// PurgeUserFiles 對應 purgeUserPhotoFiles，連同這個使用者的本機資料夾一起刪除。
// 和 Node 不同，要等帳號的資料列刪除成功才呼叫，rows 用 ForUser 事先讀好。
func (s *Service) PurgeUserFiles(ctx context.Context, userID string, rows []Row) Purged {
	return Purged{}
}

// File 是解密後的附件。
type File struct {
	Body     []byte
	MimeType string
	Filename string
}

// Read 對應 readTransactionAttachment。
func (s *Service) Read(ctx context.Context, row Row) (File, error) { return File{}, errPending }

// Location 是物件實際讀取的位置。
type Location struct{ Bucket, Endpoint string }

// Stored 是還沒解密的原始內容。Location 只有放在 S3 的附件才有。
type Stored struct {
	Body     []byte
	MimeType string
	Location *Location
}

// ReadStored 對應 readStoredTransactionAttachment。verifySource 為 true 時，另外確認檔案沒有
// 經由捷徑離開照片資料夾，以及 S3 設定和上傳時相同。
//
// 檔案不存在時，本機用 errors.Is(err, fs.ErrNotExist) 判斷，S3 用 *objectstore.ReadError 的 404。
func (s *Service) ReadStored(ctx context.Context, row Row, verifySource bool) (Stored, error) {
	return Stored{}, errPending
}

// RestoreFromBundle 對應 restoreAttachmentFromBundle：重新檢查內容，寫入目前的儲存位置並新增資料列。
// 失敗時不留下檔案。自己寫資料庫，不能在交易裡呼叫。
func (s *Service) RestoreFromBundle(ctx context.Context, userID string, row Row, body []byte) error {
	return errPending
}

// DecryptPhoto 對應 decryptPhoto，沒有加密的舊照片原樣回傳。會查資料庫，不能在交易裡呼叫。
func (s *Service) DecryptPhoto(ctx context.Context, userID string, stored []byte) ([]byte, error) {
	return nil, errPending
}

// UnwrapDEK 對應 unwrapStoredDek。ringEnabled 是 ring.Enabled 的結果，整批處理時只要查一次。
func UnwrapDEK(ctx context.Context, ring keyring.Ring, env config.Env, row dbq.UserPhotoKey, ringEnabled bool) ([]byte, error) {
	return nil, errPending
}

// Failure 是批次處理時失敗的一張照片。
type Failure struct {
	ID    string `json:"id"`
	Error string `json:"error"`
}

// Compressed 對應 CompressExistingPhotosResult。
type Compressed struct {
	Scanned      int       `json:"scanned"`
	Recompressed int       `json:"recompressed"`
	Skipped      int       `json:"skipped"`
	Failed       int       `json:"failed"`
	BytesBefore  int64     `json:"bytesBefore"`
	BytesAfter   int64     `json:"bytesAfter"`
	Errors       []Failure `json:"errors"`
}

// CompressExisting 對應 compressExistingS3Photos。可能執行好幾分鐘，
// 要讓管理員離開頁面後仍做完，請傳入 context.WithoutCancel(r.Context())。
func (s *Service) CompressExisting(ctx context.Context) (Compressed, error) {
	return Compressed{}, errPending
}

// Encrypted 對應 EncryptExistingPhotosResult。
type Encrypted struct {
	Enabled          bool      `json:"enabled"` // false 代表沒有設定照片金鑰，什麼都沒做
	Scanned          int       `json:"scanned"`
	Encrypted        int       `json:"encrypted"`
	AlreadyEncrypted int       `json:"alreadyEncrypted"`
	Skipped          int       `json:"skipped"`
	Failed           int       `json:"failed"`
	Errors           []Failure `json:"errors"`
}

// EncryptExisting 對應 encryptExistingPhotos。ctx 的注意事項和 CompressExisting 相同。
func (s *Service) EncryptExisting(ctx context.Context) (Encrypted, error) {
	return Encrypted{}, errPending
}
