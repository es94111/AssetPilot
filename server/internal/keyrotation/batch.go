package keyrotation

import (
	"bytes"
	"context"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/keyring"
)

const webhookPrefix = "whsec_" // 對應 WEBHOOK_SECRET_PREFIX

// change 是一筆已經用新金鑰加密好、還沒寫入的資料。apply 回傳換掉的筆數。
type change func(context.Context, *dbq.Queries) (int64, error)

// batch 對應 processBatch：重新加密下一批，回傳還有沒有要做的。輪替不是執行中時回傳 false。
//
// 加解密要讀取金鑰環，所以在交易之前做完。交易裡確認進度沒有被別人推進，再一起寫入密文與進度，
// 中途停電只會整批沒做，不會只做一半。
func (s *Service) batch(ctx context.Context, id string) (more bool, err error) {
	job, err := s.load(ctx, s.pool(), id)
	if err != nil || job.Status != running {
		return false, err
	}
	changes, scanned, last, err := s.reencrypt(ctx, job)
	if err != nil {
		return false, err
	}
	err = s.exclusive(ctx, operationsLock, busyRotation, func(q *dbq.Queries) error {
		more = false
		now, err := s.load(ctx, q, id)
		if err != nil || now.Status != running {
			return err
		}
		more = true
		if now.CursorID != job.CursorID || now.ToKid != job.ToKid {
			return nil // 別的執行個體做完這一批了，重讀進度再繼續
		}
		if scanned > 0 {
			var replaced int64
			for _, apply := range changes {
				n, err := apply(ctx, q)
				if err != nil {
					return err
				}
				replaced += n
			}
			return q.RotationAdvance(ctx, dbq.RotationAdvanceParams{
				ID: id, CursorID: last, Scanned: int64(scanned), Reencrypted: replaced, Now: s.d.NowMS(),
			})
		}
		left, err := remaining(ctx, q, job.Purpose, job.ToKid)
		if err != nil {
			return err
		}
		if left > 0 { // 途中被改掉，或剛好用舊金鑰新增的資料，從頭再掃一次
			return q.RotationAdvance(ctx, dbq.RotationAdvanceParams{ID: id, CursorID: "", Now: s.d.NowMS()})
		}
		more = false
		return q.RotationComplete(ctx, dbq.RotationCompleteParams{ID: id, Now: s.d.NowMS()})
	})
	return more, err
}

func (s *Service) reencrypt(ctx context.Context, job dbq.KeyringRotation) (changes []change, scanned int, last string, err error) {
	purpose := keyring.Purpose(job.Purpose)
	if purpose != keyring.PurposeAPIToken && purpose != keyring.PurposePhoto {
		return nil, 0, "", nil
	}
	target, err := s.d.Keys.ByID(ctx, purpose, job.ToKid)
	if err != nil {
		return nil, 0, "", err
	}
	defer clear(target.Secret)
	add := func(c change, err error) error {
		if c != nil {
			changes = append(changes, c)
		}
		return err
	}
	if purpose == keyring.PurposeAPIToken {
		rows, err := s.pool().RotationWebhooks(ctx, dbq.RotationWebhooksParams{After: job.CursorID, Batch: batchSize})
		if err != nil {
			return nil, 0, "", err
		}
		for _, row := range rows {
			if err := add(s.webhook(ctx, row, target)); err != nil {
				return nil, 0, "", err
			}
			last = row.ID
		}
		return changes, len(rows), last, nil
	}
	rows, err := s.pool().RotationPhotoKeys(ctx, dbq.RotationPhotoKeysParams{After: job.CursorID, Batch: batchSize})
	if err != nil {
		return nil, 0, "", err
	}
	for _, row := range rows {
		if err := add(s.photoKey(ctx, row, target)); err != nil {
			return nil, 0, "", err
		}
		last = row.UserID
	}
	return changes, len(rows), last, nil
}

// webhook 對應 rotateWebhookRow。已經是新金鑰時回傳 nil。
func (s *Service) webhook(ctx context.Context, row dbq.RotationWebhooksRow, target keyring.Key) (change, error) {
	kid, versioned := keyring.VersionedSecretKID(row.SecretEncrypted)
	if versioned && kid == target.KID {
		return nil, nil
	}
	plain, err := s.openWebhook(ctx, row.SecretEncrypted, kid, versioned)
	if err != nil {
		return nil, err
	}
	if !strings.HasPrefix(plain, webhookPrefix) || !strings.HasPrefix(plain, row.SecretPrefix) {
		return nil, fail("SECRET_VALIDATION_FAILED", "Webhook secret 結構驗證失敗")
	}
	next, err := keyring.EncryptVersionedSecret(plain, target.Secret, keyring.PurposeAPIToken, target.KID)
	if err != nil {
		return nil, err
	}
	if again, err := keyring.DecryptVersionedSecret(next, target.Secret, keyring.PurposeAPIToken, target.KID); err != nil || again != plain {
		return nil, fail("SECRET_VALIDATION_FAILED", "Webhook secret 新密文驗證失敗")
	}
	return func(ctx context.Context, q *dbq.Queries) (int64, error) {
		return q.RotationReplaceWebhook(ctx, dbq.RotationReplaceWebhookParams{ID: row.ID, Next: next, Previous: row.SecretEncrypted})
	}, nil
}

// openWebhook 對應 decryptForRotation。
func (s *Service) openWebhook(ctx context.Context, payload, kid string, versioned bool) (string, error) {
	const purpose = keyring.PurposeAPIToken
	if versioned {
		key, err := s.d.Keys.ByID(ctx, purpose, kid)
		if err != nil {
			return "", err
		}
		defer clear(key.Secret)
		return keyring.DecryptVersionedSecret(payload, key.Secret, purpose, kid)
	}
	keys, err := s.d.Keys.Legacy(ctx, purpose)
	if err != nil {
		return "", err
	}
	if len(keys) == 0 {
		return "", fail("LEGACY_KEY_MISSING", "找不到 api-token legacy key")
	}
	defer clear(keys[0].Secret)
	plain, err := keyring.DecryptSecret(payload, string(keys[0].Secret))
	if err == nil && plain == "" {
		err = fail("EMPTY_SECRET", "api-token 密文解開後為空")
	}
	return plain, err
}

// photoKey 對應 rotatePhotoRow。照片本身不動，只重新包裝每個人的 DEK。已經是新金鑰時回傳 nil。
func (s *Service) photoKey(ctx context.Context, row dbq.UserPhotoKey, target keyring.Key) (change, error) {
	if row.KeyID == target.KID {
		return nil, nil
	}
	var keys []keyring.Key
	if row.KeyID != "" {
		key, err := s.d.Keys.ByID(ctx, keyring.PurposePhoto, row.KeyID)
		if err != nil {
			return nil, err
		}
		keys = []keyring.Key{key}
	} else {
		var err error
		if keys, err = s.d.Keys.Legacy(ctx, keyring.PurposePhoto); err != nil {
			return nil, err
		}
		if len(keys) == 0 {
			return nil, fail("LEGACY_KEY_MISSING", "找不到照片 DEK legacy key")
		}
	}
	defer func() {
		for _, key := range keys {
			clear(key.Secret)
		}
	}()
	var dek []byte
	for _, key := range keys {
		var err error
		if dek, err = keyring.UnwrapDEK(key.Secret, keyring.WrappedDEK{Wrapped: row.WrappedDek, IV: row.Iv, Tag: row.Tag}); err == nil {
			break
		}
	}
	if dek == nil {
		if row.KeyID != "" {
			return nil, fail("DEK_UNWRAP_FAILED", "無法使用指定照片金鑰解開 DEK")
		}
		return nil, fail("DEK_UNWRAP_FAILED", "無法使用照片 legacy 金鑰解開 DEK")
	}
	defer clear(dek)
	next, err := keyring.WrapDEK(target.Secret, dek)
	if err != nil {
		return nil, err
	}
	again, err := keyring.UnwrapDEK(target.Secret, next)
	if err != nil {
		return nil, err
	}
	defer clear(again)
	if !bytes.Equal(again, dek) {
		return nil, fail("DEK_VALIDATION_FAILED", "照片 DEK 新包裝驗證失敗")
	}
	return func(ctx context.Context, q *dbq.Queries) (int64, error) {
		return q.RotationReplacePhotoKey(ctx, dbq.RotationReplacePhotoKeyParams{
			UserID: row.UserID, WrappedDek: next.Wrapped, Iv: next.IV, Tag: next.Tag, KeyID: target.KID,
			PreviousKeyID: row.KeyID, PreviousDek: row.WrappedDek,
		})
	}, nil
}
