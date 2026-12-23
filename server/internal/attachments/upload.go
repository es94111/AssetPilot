package attachments

import (
	"bytes"
	"cmp"
	"context"
	"errors"
	"fmt"
	"regexp"
	"strings"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/store"
)

var (
	errStorage = errors.New("照片儲存位置無效")
	// errGone 表示檔案寫好時交易已經被刪除。
	errGone  = errors.New("交易已不存在")
	serverID = regexp.MustCompile(`^[0-9a-f]{32}$`)
)

// upload 是使用者選的一張照片。
type upload struct {
	filename string
	mimeType string // 瀏覽器自報的類型，只用來拒絕，不會存進資料庫
	body     []byte
}

// badPhoto 是使用者選的檔案不能用，回 400。
type badPhoto string

func (e badPhoto) Error() string { return string(e) }

// uploaded 對應 AttachmentUploadResult。
type uploaded struct {
	ID       string `json:"id"`
	Storage  string `json:"storage"`
	Filename string `json:"filename"`
	MimeType string `json:"mimeType"`
	ByteSize int64  `json:"byteSize"`
}

// checkImage 對應 assertImageUpload。
func checkImage(size, maxBytes int64, declared string) error {
	declared = strings.ToLower(declared)
	switch {
	case size <= 0:
		return badPhoto("照片檔案無效")
	case size > maxBytes:
		return badPhoto(fmt.Sprintf("照片不可超過 %.0f MB", money.JSRound(float64(maxBytes)/1024/1024)))
	case !strings.HasPrefix(declared, "image/"):
		return badPhoto("只支援圖片檔案")
	case declared == "image/svg+xml": // SVG 可以夾帶程式
		return badPhoto("不支援 SVG 檔案")
	}
	return nil
}

// detectImage 對應 detectRasterImageMime。只相信檔案內容，不相信瀏覽器自報的類型，
// 才不會存進會在本站執行程式的檔案。
func detectImage(b []byte) (string, error) {
	at := func(offset int, text string) bool {
		return len(b) >= offset+len(text) && string(b[offset:offset+len(text)]) == text
	}
	switch {
	case bytes.HasPrefix(b, []byte("\xff\xd8\xff")):
		return "image/jpeg", nil
	case bytes.HasPrefix(b, []byte("\x89PNG\r\n\x1a\n")):
		return "image/png", nil
	case at(0, "GIF87a"), at(0, "GIF89a"):
		return "image/gif", nil
	case at(0, "RIFF") && at(8, "WEBP"):
		return "image/webp", nil
	case at(4, "ftypavif"), at(4, "ftypavis"):
		return "image/avif", nil
	case at(4, "ftypheic"), at(4, "ftypheix"), at(4, "ftyphevc"), at(4, "ftyphevx"):
		return "image/heic", nil
	}
	return "", badPhoto("照片內容無法辨識為點陣圖（不支援 SVG 或其他檔案格式）")
}

func checkUpload(in upload, maxBytes int64) (mimeType string, err error) {
	if err := checkImage(int64(len(in.body)), maxBytes, in.mimeType); err != nil {
		return "", err
	}
	return detectImage(in.body)
}

// add 對應 saveTransactionPhoto：先寫檔案，再新增資料列。
func (s *Service) add(ctx context.Context, userID, txID, storage string, maxBytes int64, in upload) (uploaded, error) {
	size := int64(len(in.body))
	mimeType, err := checkUpload(in, maxBytes)
	if err != nil {
		return uploaded{}, err
	}
	row := Row{
		ID: ids.New(), UserID: userID, TransactionID: txID, Storage: storage, Filename: in.filename,
		MimeType: mimeType, ByteSize: &size, CreatedAt: s.d.NowMS(),
	}
	err = s.store(ctx, row, in.body, func(tx pgx.Tx) error {
		// 寫檔案要花時間，這段期間交易可能被刪除。上鎖後再確認一次，才不會留下孤兒附件。
		if err := store.LockOwner(ctx, tx, "transactions", userID); err != nil {
			return err
		}
		exists, err := dbq.New(tx).AttachmentsTransactionExists(ctx, dbq.AttachmentsTransactionExistsParams{ID: txID, UserID: userID})
		if err == nil && !exists {
			err = errGone
		}
		return err
	})
	return uploaded{ID: row.ID, Storage: storage, Filename: row.Filename, MimeType: mimeType, ByteSize: size}, err
}

// RestoreFromBundle 對應 restoreAttachmentFromBundle：重新檢查內容，寫入目前的儲存位置並新增資料列。
// 失敗時不留下檔案。自己寫資料庫，不能在交易裡呼叫。
func (s *Service) RestoreFromBundle(ctx context.Context, userID string, row Row, body []byte) error {
	// 備份檔的內容由使用者提供，識別碼會用來組出路徑，格式不對就可能寫到別人的資料夾。
	switch {
	case row.ID == "":
		return errors.New("附件缺少 id")
	case !serverID.MatchString(row.ID):
		return errors.New("附件 id格式無效，拒絕還原")
	case !serverID.MatchString(row.TransactionID):
		return errors.New("交易 id格式無效，拒絕還原")
	}
	mimeType, err := detectImage(body)
	if err != nil {
		return err
	}
	storage, maxBytes, err := s.settings(ctx)
	if err != nil {
		return err
	}
	size := int64(len(body))
	if err := checkImage(size, maxBytes, mimeType); err != nil {
		return err
	}
	restored := Row{
		ID: row.ID, UserID: userID, TransactionID: row.TransactionID, Storage: storage, Filename: cmp.Or(row.Filename, "photo.jpg"),
		MimeType: mimeType, ByteSize: &size, CreatedAt: cmp.Or(row.CreatedAt, s.d.NowMS()),
	}
	// 完整備份先還原附件，再還原交易，所以這裡不檢查交易是否存在。
	return s.store(ctx, restored, body, func(pgx.Tx) error { return nil })
}

// store 寫好檔案後新增資料列，失敗時把檔案清掉。check 在同一個交易裡先執行。
func (s *Service) store(ctx context.Context, row Row, body []byte, check func(pgx.Tx) error) error {
	err := s.save(ctx, &row, body)
	if err == nil {
		err = s.d.Store.InTx(ctx, func(tx pgx.Tx) error {
			if err := check(tx); err != nil {
				return err
			}
			return dbq.New(tx).AttachmentsInsert(ctx, dbq.AttachmentsInsertParams(row))
		})
	}
	if err != nil {
		s.discard(ctx, row)
	}
	return err
}

// discard 清掉沒有資料列的檔案。
//
// 送出 COMMIT 後才斷線時，資料列可能已經寫入；兩個請求同時還原同一份備份時，
// 輸的一方會撞到主鍵，而檔案是贏的那一方在用。所以刪除前先看資料庫，查不到才刪。
func (s *Service) discard(ctx context.Context, row Row) {
	ctx = context.WithoutCancel(ctx)
	saved, err := s.queries().AttachmentsByID(ctx, row.ID)
	switch {
	case err == nil && value(saved.LocalPath) == row.localPath() && value(saved.ObjectKey) == row.objectKey():
		return
	case err != nil && !noRows(err):
		s.logRemove(row, fmt.Errorf("無法確認附件是否已經新增，先保留檔案: %w", err))
		return
	}
	s.RemoveFiles(ctx, []Row{row})
}
