package keyrotation

import (
	"bytes"
	"context"
	"encoding/base64"
	"errors"
	"fmt"
	"io"
	"maps"
	"os"
	"path/filepath"
	"slices"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/attachments"
	"github.com/es94111/AssetPilot/server/internal/backup"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/webhooks"
)

// 換機搬遷，對應 lib/keyMigration.ts。匯出時解開照片金鑰與 Webhook 密鑰，連同資料庫放進加密的搬遷包，
// 匯入時用新部署的金鑰環重新加密。只給命令列工具使用，伺服器沒有任何 API 會呼叫。

// MigrationStats 對應同名介面。
type MigrationStats struct {
	PhotoDEKs      int
	WebhookSecrets int
	SQLBytes       int64
}

// 這些資料表綁著舊部署的金鑰，匯入端會重新建立。發票連線要由每個人重新設定。
var droppedTables = []string{
	"keyring_keys", "keyring_control", "user_photo_keys", "keyring_rotations",
	"keyring_rotation_readiness", "keyring_rotation_instances", "invos_connections",
}

// transformRow 對應 transformBackupRow，回傳 false 代表不匯出這一列。
func transformRow(row *backup.Row) bool {
	if slices.Contains(droppedTables, row.Table) {
		return false
	}
	switch row.Table {
	case "webhook_subscriptions":
		row.Set("secret_encrypted", "")
	case "keyring_rotation_schedules": // 舊的輪替紀錄不會帶過去
		for column, value := range map[string]string{
			"last_rotation_id": "", "retry_count": "0", "retry_after": "0", "last_error_code": "", "last_error_at": "0",
		} {
			row.Set(column, value)
		}
	}
	return true
}

// sealed 記下加密資料的原樣，用來確認兩次讀到的是同一份。
type sealed map[string]string

// watch 收下匯出途中看到的加密資料。
func (s sealed) watch(row *backup.Row) {
	columns := map[string][]string{"webhook_subscriptions": {"id", "secret_encrypted"}, "user_photo_keys": {"user_id", "wrapped_dek"}}[row.Table]
	if columns == nil {
		return
	}
	value := func(name string) string { return string(row.Values[slices.Index(row.Columns, name)]) }
	s[row.Table+":"+value(columns[0])] = value(columns[1])
}

// collectSecrets 對應同名函式。有任何一筆解不開就中止，不產生缺資料的搬遷包。
func (s *Service) collectSecrets(ctx context.Context) (backup.MigrationSecrets, sealed, error) {
	out, seen := backup.MigrationSecrets{PhotoDEKs: []backup.MigrationPhotoDEK{}, WebhookSecrets: []backup.MigrationWebhookSecret{}}, sealed{}
	enabled, err := s.d.Keys.Enabled(ctx)
	if err != nil {
		return out, nil, err
	}
	for after := ""; ; {
		rows, err := s.pool().RotationPhotoKeys(ctx, dbq.RotationPhotoKeysParams{After: after, Batch: batchSize})
		if err != nil {
			return out, nil, err
		}
		for _, row := range rows {
			after = row.UserID
			dek, err := attachments.UnwrapDEK(ctx, s.d.Keys, s.d.Env, row, enabled)
			if err != nil {
				return out, nil, fmt.Errorf("無法解密使用者 %s 的照片金鑰，匯出中止", row.UserID)
			}
			out.PhotoDEKs = append(out.PhotoDEKs, backup.MigrationPhotoDEK{UserID: row.UserID, DEK: base64.StdEncoding.EncodeToString(dek), CreatedAt: row.CreatedAt})
			clear(dek)
			seen["user_photo_keys:"+row.UserID] = row.WrappedDek
		}
		if len(rows) < batchSize {
			break
		}
	}
	for after := ""; ; {
		rows, err := s.pool().RotationWebhooks(ctx, dbq.RotationWebhooksParams{After: after, Batch: batchSize})
		if err != nil {
			return out, nil, err
		}
		for _, row := range rows {
			after = row.ID
			secret, err := webhooks.DecryptSecret(ctx, s.d, row.SecretEncrypted)
			if err != nil {
				return out, nil, fmt.Errorf("無法解密 Webhook %s 的 secret，匯出中止", row.ID)
			}
			out.WebhookSecrets = append(out.WebhookSecrets, backup.MigrationWebhookSecret{ID: row.ID, Secret: secret})
			seen["webhook_subscriptions:"+row.ID] = row.SecretEncrypted
		}
		if len(rows) < batchSize {
			return out, seen, nil
		}
	}
}

// ExportMigration 對應 exportMigration。dst 要從頭開始寫，失敗時內容不完整，呼叫端要刪掉。
//
// 解密要在讀取資料庫快照之前做完。中間有人新增或修改密鑰時兩邊會對不上，這時回傳錯誤，重新匯出即可。
func (s *Service) ExportMigration(ctx context.Context, dst io.WriteSeeker, key []byte) (MigrationStats, error) {
	secrets, before, err := s.collectSecrets(ctx)
	if err != nil {
		return MigrationStats{}, err
	}
	_, size, err := backup.PackMigrationArchive(dst, key, secrets, s.d.Now(), func(w io.Writer) error {
		during := sealed{}
		if _, err := backup.From(s.d).CreateSQL(ctx, w, backup.SQLOptions{TransformRow: func(row *backup.Row) bool {
			during.watch(row)
			return transformRow(row)
		}}); err != nil {
			return err
		}
		if !maps.Equal(before, during) {
			return errors.New("匯出期間照片金鑰或 Webhook 密鑰有變動，請重新匯出")
		}
		return nil
	})
	if err != nil {
		return MigrationStats{}, err
	}
	return MigrationStats{len(secrets.PhotoDEKs), len(secrets.WebhookSecrets), size}, nil
}

// renewer 由 keyring.DB 實作。
type renewer interface {
	PreserveRootKEK(context.Context) (*keyring.PreservedRootKEK, error)
	CreateFreshKeyring(context.Context, *keyring.PreservedRootKEK) (map[keyring.Purpose]string, error)
}

// ImportMigration 對應 importMigration：用搬遷包取代整個資料庫，並用新的金鑰環重新加密。
//
// 匯入前先把現況存到 backupDir。中途失敗會自動還原，錯誤文字帶有那個檔案的位置。
func (s *Service) ImportMigration(ctx context.Context, src io.ReaderAt, size int64, key []byte, backupDir string) (MigrationStats, error) {
	var none MigrationStats
	payload, err := backup.UnpackMigrationArchive(src, size, key)
	if err != nil {
		return none, err
	}
	ring, ok := s.d.Keys.(renewer)
	if !ok {
		return none, errors.New("這個金鑰環不能重新建立")
	}
	preserved, err := ring.PreserveRootKEK(ctx) // 還原會清掉，要先留下來
	if err != nil {
		return none, err
	}
	if preserved == nil {
		root, err := keyring.ParseRootKEK(s.d.Env.Get("KEYRING_ROOT_KEK"))
		if err != nil {
			return none, err
		}
		if root == nil {
			return none, errors.New("必須設定新的 KEYRING_ROOT_KEK 才能匯入")
		}
		clear(root)
	}
	before, err := s.saveCurrent(ctx, backupDir)
	if err != nil {
		return none, err
	}
	backups := backup.From(s.d)
	err = backups.RestoreSQL(ctx, payload.SQL, backup.RestoreOptions{})
	if err == nil {
		_, err = ring.CreateFreshKeyring(ctx, preserved)
	}
	if err == nil {
		err = s.applySecrets(ctx, payload.Secrets)
	}
	if err != nil {
		if undo := backups.RestoreSQL(context.WithoutCancel(ctx), backup.SQLFile(before), backup.RestoreOptions{}); undo != nil {
			return none, fmt.Errorf("匯入失敗，也無法還原。匯入前的資料庫在 %s：%w", before, errors.Join(err, undo))
		}
		return none, fmt.Errorf("匯入失敗，已還原至匯入前狀態（%s）：%w", before, err)
	}
	return MigrationStats{len(payload.Secrets.PhotoDEKs), len(payload.Secrets.WebhookSecrets), payload.SQLBytes}, nil
}

func (s *Service) saveCurrent(ctx context.Context, dir string) (path string, err error) {
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return "", err
	}
	path = filepath.Join(dir, fmt.Sprintf("before-migration-%d.sql", s.d.NowMS()))
	f, err := os.OpenFile(path, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0o600)
	if err != nil {
		return "", err
	}
	defer func() {
		if err = errors.Join(err, f.Close()); err != nil {
			_ = os.Remove(path) // 不完整的副本不能留著，會被誤認成可以還原
		}
	}()
	if _, err := backup.From(s.d).CreateSQL(ctx, f, backup.SQLOptions{}); err != nil {
		return "", err
	}
	return path, f.Sync()
}

// applySecrets 對應 applySecrets 與 verifySecrets：寫入後在同一個交易讀回來核對，全部相同才算完成。
func (s *Service) applySecrets(ctx context.Context, secrets backup.MigrationSecrets) error {
	keys := map[keyring.Purpose]keyring.Key{}
	for _, p := range keyring.Purposes {
		key, ok, err := s.d.Keys.Active(ctx, p)
		if err != nil {
			return err
		}
		if !ok {
			return fmt.Errorf("驗證失敗：缺少 %s active key", p)
		}
		defer clear(key.Secret)
		keys[p] = key
	}
	photo, token := keys[keyring.PurposePhoto], keys[keyring.PurposeAPIToken]
	return s.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		q := s.queries(tx)
		for _, item := range secrets.PhotoDEKs {
			if err := applyPhoto(ctx, q, item, photo); err != nil {
				return err
			}
		}
		for _, item := range secrets.WebhookSecrets {
			payload, err := keyring.EncryptVersionedSecret(item.Secret, token.Secret, keyring.PurposeAPIToken, token.KID)
			if err != nil {
				return err
			}
			n, err := q.RotationReplaceWebhook(ctx, dbq.RotationReplaceWebhookParams{ID: item.ID, Next: payload, Previous: ""})
			if err != nil {
				return err
			}
			stored, err := q.RotationWebhook(ctx, item.ID)
			if err != nil && !missing(err) {
				return err
			}
			if plain, err := keyring.DecryptVersionedSecret(stored, token.Secret, keyring.PurposeAPIToken, token.KID); n != 1 || err != nil || plain != item.Secret {
				return fmt.Errorf("驗證失敗：Webhook %s 的 secret 不一致", item.ID)
			}
		}
		left, err := q.RotationWebhooksLeft(ctx, token.KID)
		if err == nil && left > 0 {
			err = fmt.Errorf("驗證失敗：有 %d 個 Webhook 沒有 secret", left)
		}
		return err
	})
}

func applyPhoto(ctx context.Context, q *dbq.Queries, item backup.MigrationPhotoDEK, key keyring.Key) error {
	dek, err := base64.StdEncoding.DecodeString(item.DEK)
	if err != nil {
		return err
	}
	defer clear(dek)
	w, err := keyring.WrapDEK(key.Secret, dek)
	if err != nil {
		return err
	}
	if _, err := q.AttachmentsInsertPhotoKey(ctx, dbq.AttachmentsInsertPhotoKeyParams{
		UserID: item.UserID, WrappedDek: w.Wrapped, Iv: w.IV, Tag: w.Tag, KeyID: key.KID, CreatedAt: item.CreatedAt,
	}); err != nil {
		return err
	}
	row, err := q.AttachmentsPhotoKey(ctx, item.UserID)
	if missing(err) {
		return fmt.Errorf("驗證失敗：缺少使用者 %s 的照片金鑰", item.UserID)
	}
	if err != nil {
		return err
	}
	again, err := keyring.UnwrapDEK(key.Secret, keyring.WrappedDEK{Wrapped: row.WrappedDek, IV: row.Iv, Tag: row.Tag})
	defer clear(again)
	if err != nil || !bytes.Equal(again, dek) {
		return fmt.Errorf("驗證失敗：使用者 %s 的照片金鑰不一致", item.UserID)
	}
	return nil
}
