package keyrotation

import (
	"context"
	"errors"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/store"
)

// MasterKeyResult 是 RotateMasterKey 的結果。Failed 是兩把金鑰都解不開的使用者。
type MasterKeyResult struct {
	Scanned, Pending, Already int
	Failed                    []string
}

// RotateMasterKey 對應 tools/rotate-photo-master-key.ts，只給還沒啟用金鑰環的安裝使用。
//
// 把每個人的照片金鑰改用 PHOTO_MASTER_KEY 包起來，舊的那一把放在 PHOTO_MASTER_KEY_OLD，照片本身不動。
// 全部都解得開才寫入，apply 是 false 時只檢查。已經換過的會略過，可以重複執行。
func RotateMasterKey(ctx context.Context, env config.Env, apply bool) (MasterKeyResult, error) {
	var out MasterKeyResult
	old, err := keyring.LoadPreviousMasterKey(env)
	if err != nil {
		return out, err
	}
	defer clear(old)
	next, err := keyring.LoadMasterKey(env)
	if err != nil {
		return out, err
	}
	defer clear(next)
	if old == nil || next == nil {
		return out, errors.New("未設定 " + map[bool]string{true: "PHOTO_MASTER_KEY_OLD", false: "PHOTO_MASTER_KEY"}[old == nil])
	}
	conn, err := store.OpenDirect(ctx, env)
	if err != nil {
		return out, err
	}
	defer func() { _ = conn.Close(context.WithoutCancel(ctx)) }()
	return out, pgx.BeginFunc(ctx, conn, func(tx pgx.Tx) error {
		q := dbq.New(tx)
		if err := q.RotationLock(ctx, operationsLock); err != nil {
			return err
		}
		enabled, err := q.RotationKeyringEnabled(ctx)
		if err != nil {
			return err
		}
		if enabled != 0 {
			return errors.New("金鑰環已啟用；請使用 rotate:key --purpose=photo，不可混用舊式的照片金鑰輪替")
		}
		rows, err := q.RotationLockPhotoKeys(ctx)
		if err != nil {
			return err
		}
		out.Scanned = len(rows)
		var changes []dbq.RotationRewrapPhotoKeyParams
		for _, row := range rows {
			if row.KeyID != "" {
				return errors.New("發現由金鑰環管理的照片金鑰；拒絕執行舊式的照片金鑰輪替")
			}
			wrapped := keyring.WrappedDEK{Wrapped: row.WrappedDek, IV: row.Iv, Tag: row.Tag}
			if dek, err := keyring.UnwrapDEK(old, wrapped); err == nil {
				renewed, err := keyring.WrapDEK(next, dek)
				clear(dek)
				if err != nil {
					return err
				}
				changes = append(changes, dbq.RotationRewrapPhotoKeyParams{WrappedDek: renewed.Wrapped, Iv: renewed.IV, Tag: renewed.Tag, UserID: row.UserID})
				continue
			}
			dek, err := keyring.UnwrapDEK(next, wrapped)
			clear(dek)
			if err != nil {
				out.Failed = append(out.Failed, row.UserID)
				continue
			}
			out.Already++
		}
		out.Pending = len(changes)
		if !apply || len(out.Failed) > 0 {
			return nil
		}
		for _, change := range changes {
			if err := q.RotationRewrapPhotoKey(ctx, change); err != nil {
				return err
			}
		}
		return nil
	})
}
