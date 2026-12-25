package attachments

import (
	"context"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/ledger"
	"github.com/es94111/AssetPilot/server/internal/store"

	"github.com/jackc/pgx/v5"
)

const (
	storageLocal = "local"
	storageS3    = "s3"
)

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

func (r Row) localPath() string { return value(r.LocalPath) }
func (r Row) objectKey() string { return value(r.ObjectKey) }

// value 把 NULL 當成零值，對應 row.xxx || ""。
func value[T any](p *T) (v T) {
	if p != nil {
		v = *p
	}
	return v
}

func rowsOf(found []dbq.TransactionAttachment, err error) ([]Row, error) {
	if err != nil {
		return nil, err
	}
	rows := make([]Row, len(found))
	for i, r := range found {
		rows[i] = Row(r)
	}
	return rows, nil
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
	return rowsOf(dbq.New(db).AttachmentsForTransaction(ctx, dbq.AttachmentsForTransactionParams{UserID: userID, TransactionID: txID}))
}

// Items 把 List 的結果轉成回應格式，附件清單與交易明細共用。ledgerID 是 id.Ledger.ID。
func Items(rows []Row, ledgerID string) []Item {
	return fileItems(rows, ledgerID, "/api/")
}

// RequestItems 只回傳與目前授權方式一致的相對下載路徑。
func RequestItems(rows []Row, ledgerID, path string) []Item {
	if strings.HasPrefix(path, "/api/v1/ledger/") {
		return fileItems(rows, ledgerID, "/api/v1/ledger/")
	}
	return Items(rows, ledgerID)
}

func fileItems(rows []Row, ledgerID, prefix string) []Item {
	items := make([]Item, len(rows))
	for i, r := range rows {
		items[i] = Item{
			ID: r.ID, Filename: r.Filename, MimeType: r.MimeType, ByteSize: value(r.ByteSize), Storage: r.Storage, CreatedAt: r.CreatedAt,
			URL: ledger.FileURL(prefix+"transactions/"+r.TransactionID+"/attachments/"+r.ID+"/file", ledgerID),
		}
	}
	return items
}

// ForUser 讀取這個使用者的所有附件。刪除帳號時在交易內先讀，成功後交給 PurgeUserFiles。
func ForUser(ctx context.Context, db dbq.DBTX, userID string) ([]Row, error) {
	return rowsOf(dbq.New(db).AttachmentsForUser(ctx, userID))
}

// DeleteForTransactions 對應 deleteTransactionAttachments 的資料庫部分，用法見套件說明。
func DeleteForTransactions(ctx context.Context, tx dbq.DBTX, userID string, txIDs []string) ([]Row, error) {
	return rowsOf(dbq.New(tx).AttachmentsDeleteForTransactions(ctx, dbq.AttachmentsDeleteForTransactionsParams{UserID: userID, TransactionIds: txIDs}))
}

// Service 由 From 取得，讀寫實體檔與照片金鑰。
type Service struct{ d *core.Deps }

// From 回傳整個程式共用的 Service。
func From(d *core.Deps) *Service {
	return core.Shared(d, func(d *core.Deps) *Service { return &Service{d: d} })
}

func (s *Service) queries() *dbq.Queries { return dbq.New(s.d.Store.Pool) }

// Delete 對應 deleteTransactionAttachment，附件不存在時回傳 false。自己開交易，不能在交易裡呼叫。
//
// Node 先刪實體檔才刪資料列，資料庫失敗就會留下打不開的附件，這裡改成相反的順序。
func (s *Service) Delete(ctx context.Context, userID, txID, attachmentID string) (bool, error) {
	var removed []Row
	err := s.d.Store.InTx(ctx, func(tx pgx.Tx) (err error) {
		if err = store.LockOwner(ctx, tx, "transactions", userID); err != nil {
			return err
		}
		removed, err = rowsOf(dbq.New(tx).AttachmentsDelete(ctx, dbq.AttachmentsDeleteParams{ID: attachmentID, TransactionID: txID, UserID: userID}))
		return err
	})
	if err != nil || len(removed) == 0 {
		return false, err
	}
	s.RemoveFiles(ctx, removed)
	return true, nil
}
