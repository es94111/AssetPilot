package attachments

import (
	"bytes"
	"context"
	"errors"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/store"
)

// 每個使用者有一把自己的 DEK，由主金鑰包起來存在 user_photo_keys。
// 刪掉那一列，這個人的照片就再也解不開。

var (
	errNoUserKey  = errors.New("找不到使用者照片金鑰，無法解密")
	errKeyChanged = errors.New("照片金鑰正在輪替，請再試一次")
)

// nodeError 是 Node 或 sharp 原本的英文訊息，會直接出現在回應裡，不能改寫。
type nodeError string

func (e nodeError) Error() string { return string(e) }

// errCorrupt 是 AES-GCM 驗證失敗，代表金鑰不對或內容損毀。
const errCorrupt nodeError = "Unsupported state or unable to authenticate data"

func noRows(err error) bool { return errors.Is(err, pgx.ErrNoRows) }

// wrappingKey 是目前用來包裝新 DEK 的金鑰，對應 isPhotoEncryptionEnabled 與 getUserDek 選金鑰的部分。
// Secret 是 nil 代表沒有啟用照片加密，KID 是空字串代表使用 PHOTO_MASTER_KEY。
func (s *Service) wrappingKey(ctx context.Context) (keyring.Key, error) {
	enabled, err := s.d.Keys.Enabled(ctx)
	if err != nil {
		return keyring.Key{}, err
	}
	if enabled {
		key, _, err := s.d.Keys.Active(ctx, keyring.PurposePhoto)
		return key, err
	}
	master, err := keyring.LoadMasterKey(s.d.Env)
	return keyring.Key{Secret: master}, err
}

// EncryptPhoto 對應 encryptPhoto，沒有啟用照片加密時原樣回傳。會查資料庫，不能在交易裡呼叫。
func (s *Service) EncryptPhoto(ctx context.Context, userID string, plain []byte) ([]byte, error) {
	dek, err := s.createDEK(ctx, userID)
	if err != nil || dek == nil {
		return plain, err
	}
	defer clear(dek)
	return keyring.EncryptPhoto(dek, plain)
}

// DecryptPhoto 對應 decryptPhoto，沒有加密的舊照片原樣回傳。會查資料庫，不能在交易裡呼叫。
func (s *Service) DecryptPhoto(ctx context.Context, userID string, stored []byte) ([]byte, error) {
	if !keyring.IsEncryptedPhoto(stored) {
		return stored, nil
	}
	row, err := s.queries().AttachmentsPhotoKey(ctx, userID)
	if noRows(err) || err == nil && row.WrappedDek == "" {
		return nil, errNoUserKey
	}
	if err != nil {
		return nil, err
	}
	dek, err := s.unwrap(ctx, row)
	if err != nil {
		return nil, err
	}
	defer clear(dek)
	plain, err := keyring.DecryptPhoto(dek, stored)
	if err != nil {
		return nil, errCorrupt
	}
	return plain, nil
}

func (s *Service) unwrap(ctx context.Context, row dbq.UserPhotoKey) ([]byte, error) {
	enabled, err := s.d.Keys.Enabled(ctx)
	if err != nil {
		return nil, err
	}
	return UnwrapDEK(ctx, s.d.Keys, s.d.Env, row, enabled)
}

// createDEK 對應 getUserDek(userId, true)，沒有啟用加密時回傳 nil。
//
// 金鑰要在交易外取得，否則會多占一條連線。取得之後可能剛好輪替，
// 所以在輪替用的鎖裡確認它還是使用中的那一把，不是就重新來過。
func (s *Service) createDEK(ctx context.Context, userID string) ([]byte, error) {
	for range 3 {
		key, err := s.wrappingKey(ctx)
		if err != nil || key.Secret == nil {
			return nil, err
		}
		row, err := s.queries().AttachmentsPhotoKey(ctx, userID)
		if noRows(err) {
			row, err = s.insertDEK(ctx, userID, key)
		}
		clear(key.Secret)
		if errors.Is(err, errKeyChanged) {
			continue
		}
		if err != nil {
			return nil, err
		}
		return s.unwrap(ctx, row)
	}
	return nil, errKeyChanged
}

func (s *Service) insertDEK(ctx context.Context, userID string, key keyring.Key) (row dbq.UserPhotoKey, err error) {
	dek := keyring.NewDEK()
	defer clear(dek)
	wrapped, err := keyring.WrapDEK(key.Secret, dek)
	if err != nil {
		return row, err
	}
	err = s.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		if err := store.HoldOwner(ctx, tx, userID); err != nil {
			return err
		}
		q := dbq.New(tx)
		if err := q.AttachmentsLockKeyRotation(ctx); err != nil {
			return err
		}
		enabled, err := q.KeyringEnabled(ctx)
		if err != nil {
			return err
		}
		if enabled {
			active, err := q.KeyringActiveKey(ctx, string(keyring.PurposePhoto))
			if err != nil && !noRows(err) {
				return err
			}
			if active.Kid != key.KID {
				return errKeyChanged
			}
		}
		if enabled != (key.KID != "") {
			return errKeyChanged
		}
		if _, err := q.AttachmentsInsertPhotoKey(ctx, dbq.AttachmentsInsertPhotoKeyParams{
			UserID: userID, WrappedDek: wrapped.Wrapped, Iv: wrapped.IV, Tag: wrapped.Tag, KeyID: key.KID, CreatedAt: s.d.NowMS(),
		}); err != nil {
			return err
		}
		// 別的請求可能搶先建立，一律以資料庫裡的那一把為準。
		row, err = q.AttachmentsPhotoKey(ctx, userID)
		return err
	})
	return row, err
}

// UnwrapDEK 對應 unwrapStoredDek。ringEnabled 是 ring.Enabled 的結果，整批處理時只要查一次。
func UnwrapDEK(ctx context.Context, ring keyring.Ring, env config.Env, row dbq.UserPhotoKey, ringEnabled bool) ([]byte, error) {
	wrapped := keyring.WrappedDEK{Wrapped: row.WrappedDek, IV: row.Iv, Tag: row.Tag}
	if row.KeyID != "" {
		key, err := ring.ByID(ctx, keyring.PurposePhoto, row.KeyID)
		if err != nil {
			return nil, err
		}
		return tryKeys(wrapped, [][]byte{key.Secret})
	}
	if ringEnabled {
		legacy, err := ring.Legacy(ctx, keyring.PurposePhoto)
		if err != nil {
			return nil, err
		}
		if len(legacy) == 0 {
			return nil, errors.New("找不到照片 DEK 的相容金鑰，無法解密")
		}
		secrets := make([][]byte, len(legacy))
		for i, k := range legacy {
			secrets[i] = k.Secret
		}
		return tryKeys(wrapped, secrets)
	}
	current, err := keyring.LoadMasterKey(env)
	if err != nil {
		return nil, err
	}
	previous, err := keyring.LoadPreviousMasterKey(env)
	if err != nil {
		return nil, err
	}
	switch {
	case current == nil && previous == nil:
		return nil, errors.New("照片已加密，但未設定 PHOTO_MASTER_KEY，無法解密")
	case current == nil:
		dek, err := tryKeys(wrapped, [][]byte{previous})
		if err != nil {
			return nil, errors.New("無法使用設定的照片主金鑰解開 DEK")
		}
		return dek, nil
	case previous == nil || bytes.Equal(current, previous):
		return tryKeys(wrapped, [][]byte{current})
	}
	return tryKeys(wrapped, [][]byte{current, previous})
}

// tryKeys 依序嘗試，並清掉傳入的金鑰。
func tryKeys(wrapped keyring.WrappedDEK, secrets [][]byte) (dek []byte, err error) {
	for _, secret := range secrets {
		if dek == nil {
			dek, err = keyring.UnwrapDEK(secret, wrapped)
		}
		clear(secret)
	}
	if err != nil {
		return nil, errCorrupt
	}
	return dek, nil
}
