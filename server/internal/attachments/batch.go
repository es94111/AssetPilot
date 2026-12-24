package attachments

import (
	"cmp"
	"context"
	"errors"
	"os"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/objectstore"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

// Failure 是批次處理時失敗的一張照片。
type Failure struct {
	ID    string `json:"id"`
	Error string `json:"error"`
}

func (s *Service) failure(row Row, err error) Failure {
	s.d.Log.Warn("照片批次處理失敗", "event", "attachment_batch_failed", "attachmentId", row.ID, "err", err, "cause", errors.Unwrap(err))
	return Failure{ID: row.ID, Error: textx.Slice(err.Error(), 200)}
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
	out := Compressed{Errors: []Failure{}}
	rows, err := rowsOf(s.queries().AttachmentsInS3(ctx))
	if err != nil || len(rows) == 0 {
		return out, err
	}
	cfg, err := s.s3Config()
	if err != nil {
		return out, err
	}
	for _, row := range rows {
		if ctx.Err() != nil {
			return out, ctx.Err()
		}
		out.Scanned++
		before, after, err := s.compressOne(ctx, cfg, row)
		switch {
		case err != nil:
			out.Failed++
			out.Errors = append(out.Errors, s.failure(row, err))
		case after == 0:
			out.Skipped++
		default:
			out.Recompressed++
			out.BytesBefore += before
			out.BytesAfter += after
		}
	}
	return out, nil
}

// compressOne 壓縮一張照片。不需要處理時 after 是 0。
//
// 壓縮後寫到新的位置，再用一次更新切換。Node 直接覆寫原檔，程式剛好在更新資料庫之前結束時，
// 記錄的大小就永遠不對，之後每一次完整備份都會失敗。
func (s *Service) compressOne(ctx context.Context, cfg objectstore.Config, row Row) (before, after int64, err error) {
	if row.objectKey() == "" || len(row.MimeType) < 6 || row.MimeType[:6] != "image/" {
		return 0, 0, nil
	}
	client := objectstore.From(s.d)
	object, err := client.Get(ctx, cfg, row.objectKey())
	if err != nil {
		return 0, 0, err
	}
	original, err := s.DecryptPhoto(ctx, row.UserID, object.Body)
	if err != nil {
		return 0, 0, err
	}
	small, err := recompress(original)
	if err != nil || small == nil {
		return 0, 0, err
	}
	stored, err := s.EncryptPhoto(ctx, row.UserID, small)
	if err != nil {
		return 0, 0, err
	}
	size, key := int64(len(small)), objectstore.JoinKey(cfg.Prefix, row.UserID+"/"+row.TransactionID+"/"+row.ID+"-"+ids.New()[:8]+".jpg")
	next := row
	next.ObjectKey, next.MimeType, next.ByteSize = &key, "image/jpeg", &size
	var n int64
	if _, err = client.Put(ctx, cfg, key, stored, next.MimeType); err == nil {
		n, err = s.queries().AttachmentsSetCompressed(ctx, dbq.AttachmentsSetCompressedParams{
			ByteSize: &size, MimeType: next.MimeType, NewKey: key, ID: row.ID, OldKey: row.objectKey(),
		})
	}
	switch {
	case err != nil: // 也可能已經寫入才斷線，所以由 discard 看資料庫記的是哪一個位置
		s.discard(ctx, next)
		return 0, 0, err
	case n == 0: // 處理到一半時附件被刪除
		s.RemoveFiles(ctx, []Row{next})
		return 0, 0, nil
	}
	s.RemoveFiles(ctx, []Row{row})
	return int64(len(original)), size, nil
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
	out := Encrypted{Errors: []Failure{}}
	key, err := s.wrappingKey(ctx)
	clear(key.Secret)
	if err != nil || key.Secret == nil {
		return out, err
	}
	out.Enabled = true
	rows, err := rowsOf(s.queries().AttachmentsAll(ctx))
	if err != nil {
		return out, err
	}
	for _, row := range rows {
		if ctx.Err() != nil {
			return out, ctx.Err()
		}
		out.Scanned++
		hasFile := row.Storage == storageLocal && row.localPath() != "" || row.Storage == storageS3 && row.objectKey() != ""
		if !hasFile {
			out.Skipped++
			continue
		}
		done, err := s.encryptOne(ctx, row)
		switch {
		case err != nil:
			out.Failed++
			out.Errors = append(out.Errors, s.failure(row, err))
		case done:
			out.Encrypted++
		default:
			out.AlreadyEncrypted++
		}
	}
	return out, nil
}

// encryptOne 把一張明文照片換成密文，已經是密文時回傳 false。
func (s *Service) encryptOne(ctx context.Context, row Row) (bool, error) {
	stored, err := s.ReadStored(ctx, row, false)
	if err != nil || keyring.IsEncryptedPhoto(stored.Body) {
		return false, err
	}
	sealed, err := s.EncryptPhoto(ctx, row.UserID, stored.Body)
	if err != nil {
		return false, err
	}
	if row.Storage == storageS3 {
		cfg, err := s.s3Config()
		if err != nil {
			return false, err
		}
		if _, err := objectstore.From(s.d).Put(ctx, cfg, row.objectKey(), sealed, cmp.Or(row.MimeType, "application/octet-stream")); err != nil {
			return false, err
		}
	} else if err := s.overwriteLocal(row, sealed); err != nil {
		return false, err
	}
	// 處理到一半時附件被刪除，剛才的寫入又把檔案放回去了。
	if _, err := s.queries().AttachmentsByID(ctx, row.ID); noRows(err) {
		s.RemoveFiles(ctx, []Row{row})
	}
	return true, nil
}

func (s *Service) overwriteLocal(row Row, body []byte) error {
	root, err := s.root()
	if err != nil {
		return err
	}
	target, err := within(root, row.localPath())
	if err != nil {
		return err
	}
	if _, err := os.Stat(target); err != nil {
		return hidePath(err)
	}
	return writeLocal(target, body)
}
