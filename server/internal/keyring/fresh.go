package keyring

import (
	"context"
	"errors"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
)

// PreservedRootKEK 是還原資料庫以前先留下來的 OpenBao 密文，不含 root KEK 本身。
type PreservedRootKEK struct {
	Wrapped   string
	UpdatedAt int64
}

// PreserveRootKEK 對應搬遷工具的 resolveRootKek 與 preservedRootKekWrap。
//
// 還原會清掉 keyring_control，所以要在還原「之前」呼叫，再把結果交給 CreateFreshKeyring。
// 來源是環境變數時回傳 nil。
func (d *DB) PreserveRootKEK(ctx context.Context) (*PreservedRootKEK, error) {
	end, err := d.beginSetup(ctx)
	if err != nil {
		return nil, err
	}
	defer end()
	if !d.usesOpenBao() {
		return nil, nil
	}
	if err := d.resolveRootKEK(ctx); err != nil {
		return nil, err
	}
	row, err := d.q.KeyringRootKEK(ctx)
	if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		return nil, err
	}
	if row.RootKekWrapped == "" {
		return nil, errors.New("OpenBao 模式需先透過 OpenBao 解析 Root KEK")
	}
	return &PreservedRootKEK{Wrapped: row.RootKekWrapped, UpdatedAt: row.RootKekUpdatedAt}, nil
}

// CreateFreshKeyring 對應 createFreshKeyring：刪除所有用途金鑰，換成新的亂數金鑰並啟用。
//
// 只給一次性搬遷匯入使用，呼叫後舊的密文都無法解開。回傳每種用途的新 kid。
// root KEK 用目前設定的那一把，不由呼叫端傳入。
func (d *DB) CreateFreshKeyring(ctx context.Context, preserved *PreservedRootKEK) (map[Purpose]string, error) {
	end, err := d.beginSetup(ctx)
	if err != nil {
		return nil, err
	}
	defer end()
	root, err := d.rootKEK()
	if err != nil {
		return nil, err
	}
	if root == nil {
		return nil, configError("必須設定新的 KEYRING_ROOT_KEK 才能匯入")
	}
	if d.usesOpenBao() != (preserved != nil) {
		// 少了密文，重新啟動後就再也解不開剛建立的金鑰。
		return nil, configError("保留的 root KEK 與 KEYRING_ROOT_KEK_PROVIDER 不符")
	}
	control := dbq.KeyringReplaceControlParams{Now: d.o.Now().UnixMilli(), Provider: "env"}
	if preserved != nil {
		control.Provider, control.Wrapped, control.RootUpdatedAt = "openbao", preserved.Wrapped, preserved.UpdatedAt
	}
	defer d.ClearCache()
	var kids map[Purpose]string
	err = d.o.Store.InTx(ctx, func(tx pgx.Tx) error {
		// 舊版匯出檔還原後可能沒有這張表或這些欄位，定義和 lib/db.ts 相同。
		if _, err := tx.Exec(ctx, freshControlTable); err != nil {
			return err
		}
		q := dbq.New(tx)
		if err := q.KeyringLockInitialize(ctx); err != nil {
			return err
		}
		if err := q.KeyringDeleteKeys(ctx); err != nil {
			return err
		}
		kids = map[Purpose]string{}
		for _, p := range Purposes {
			secret := randomKey()
			kid, err := d.insert(ctx, q, p, secret, root, "active", false)
			clear(secret)
			if err != nil {
				return err
			}
			kids[p] = kid
		}
		return q.KeyringReplaceControl(ctx, control)
	})
	if err != nil {
		return nil, err
	}
	return kids, nil
}

// 查詢協定一次只能執行一句，所以用 DO 包起來。
const freshControlTable = `DO $$ BEGIN
CREATE TABLE IF NOT EXISTS keyring_control (
  id BIGINT PRIMARY KEY CHECK (id = 1),
  enabled BIGINT NOT NULL DEFAULT 0,
  created_at BIGINT NOT NULL DEFAULT 0,
  updated_at BIGINT NOT NULL DEFAULT 0
);
ALTER TABLE keyring_control ADD COLUMN IF NOT EXISTS root_kek_provider TEXT NOT NULL DEFAULT 'env';
ALTER TABLE keyring_control ADD COLUMN IF NOT EXISTS root_kek_wrapped TEXT NOT NULL DEFAULT '';
ALTER TABLE keyring_control ADD COLUMN IF NOT EXISTS root_kek_updated_at BIGINT NOT NULL DEFAULT 0;
END $$`
