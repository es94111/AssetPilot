package keyring

import (
	"context"
	"errors"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
)

// Enabled 對應 isKeyringEnabled。其他程序啟用金鑰環後，這裡會先驗證金鑰再回傳 true。
func (d *DB) Enabled(ctx context.Context) (bool, error) {
	enabled, err := d.q.KeyringEnabled(ctx)
	if err != nil {
		return false, err
	}
	d.mu.Lock()
	checked, verified := d.checked, d.enabled
	d.mu.Unlock()
	if !enabled && checked && !d.activationRequested() {
		return false, nil
	}
	if enabled && checked && verified {
		return true, nil
	}
	return d.Initialize(ctx)
}

// Active 對應 getActiveKey。啟用後才設定 PHOTO_MASTER_KEY 時，會在第一次使用時寫入。
func (d *DB) Active(ctx context.Context, p Purpose) (Key, bool, error) {
	enabled, err := d.Enabled(ctx)
	if err != nil || !enabled {
		return Key{}, false, err
	}
	root, err := d.requireRootKEK()
	if err != nil {
		return Key{}, false, err
	}
	row, err := d.q.KeyringActiveKey(ctx, string(p))
	if errors.Is(err, pgx.ErrNoRows) {
		if p != PurposePhoto {
			return Key{}, false, configError("Keyring is enabled but the active %s key is missing", p)
		}
		secret, configErr := d.configured(PurposePhoto)
		if configErr != nil || secret == nil {
			return Key{}, false, configErr
		}
		defer clear(secret)
		err = d.o.Store.InTx(ctx, func(tx pgx.Tx) error {
			var err error
			row, err = d.seedPhoto(ctx, tx, secret, root)
			return err
		})
	}
	if err != nil {
		return Key{}, false, err
	}
	key, err := d.unwrap(row, root)
	return key, err == nil, err
}

func (d *DB) seedPhoto(ctx context.Context, tx pgx.Tx, secret, root []byte) (dbq.KeyringKey, error) {
	q := dbq.New(tx)
	if err := q.KeyringLockPhotoSeed(ctx); err != nil {
		return dbq.KeyringKey{}, err
	}
	row, err := q.KeyringActiveKey(ctx, string(PurposePhoto))
	if !errors.Is(err, pgx.ErrNoRows) {
		return row, err
	}
	if _, err := d.insert(ctx, q, PurposePhoto, secret, root, "active", true); err != nil {
		return dbq.KeyringKey{}, err
	}
	return q.KeyringActiveKey(ctx, string(PurposePhoto))
}

// ByID 對應 getKeyById。
func (d *DB) ByID(ctx context.Context, p Purpose, kid string) (Key, error) {
	return d.find(ctx, p, kid, "Unknown or retired %s key id %s", func() (dbq.KeyringKey, error) {
		return d.q.KeyringUsableKey(ctx, dbq.KeyringUsableKeyParams{Purpose: string(p), Kid: kid})
	})
}

// Pending 對應 getPendingKeyById。
func (d *DB) Pending(ctx context.Context, p Purpose, kid string) (Key, error) {
	return d.find(ctx, p, kid, "Unknown pending %s key id %s", func() (dbq.KeyringKey, error) {
		return d.q.KeyringPendingKey(ctx, dbq.KeyringPendingKeyParams{Purpose: string(p), Kid: kid})
	})
}

func (d *DB) find(ctx context.Context, p Purpose, kid, missing string, query func() (dbq.KeyringKey, error)) (Key, error) {
	enabled, err := d.Enabled(ctx)
	if err != nil {
		return Key{}, err
	}
	if !enabled {
		return Key{}, unknownKey("Keyring is not enabled")
	}
	root, err := d.requireRootKEK()
	if err != nil {
		return Key{}, err
	}
	if !keyID.MatchString(kid) { // 由使用者的憑證提供，含有 \0 時資料庫會回錯誤，不能當成伺服器故障
		return Key{}, unknownKey(missing, p, kid)
	}
	row, err := query()
	if errors.Is(err, pgx.ErrNoRows) {
		return Key{}, unknownKey(missing, p, kid)
	}
	if err != nil {
		return Key{}, err
	}
	return d.unwrap(row, root)
}

// Legacy 對應 getLegacyKeys。只有照片可以同時有多把，因為換過主金鑰的照片沒有記錄是哪一把。
func (d *DB) Legacy(ctx context.Context, p Purpose) ([]Key, error) {
	enabled, err := d.Enabled(ctx)
	if err != nil || !enabled {
		return nil, err
	}
	root, err := d.requireRootKEK()
	if err != nil {
		return nil, err
	}
	rows, err := d.q.KeyringLegacyKeys(ctx, string(p))
	if err != nil {
		return nil, err
	}
	if p != PurposePhoto && len(rows) > 1 {
		return nil, configError("Multiple legacy %s keys are enabled", p)
	}
	keys := make([]Key, 0, len(rows))
	for _, row := range rows {
		key, err := d.unwrap(row, root)
		if err != nil {
			return nil, err
		}
		keys = append(keys, key)
	}
	return keys, nil
}
