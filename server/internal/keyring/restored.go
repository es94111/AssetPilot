package keyring

import (
	"context"
	"errors"
	"fmt"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
)

// ErrRootKEKMismatch 表示目前設定的 root KEK 解不開資料庫裡的金鑰環。
var ErrRootKEKMismatch = errors.New("目前的根金鑰解不開這份金鑰環")

// VerifyRestored 確認 tx 裡剛還原、還沒提交的金鑰環，之後能通過 Initialize。
//
// 解不開時回傳 ErrRootKEKMismatch，提交後會沒有人能登入。使用 OpenBao 時，備份可能來自另一個資料庫，
// root KEK 的密文不同，要向 OpenBao 解一次，所以這是少數在交易裡對外連線的地方。
// 提交成功後呼叫 adopt，讓這個程序改用備份的 root KEK。
func (d *DB) VerifyRestored(ctx context.Context, tx pgx.Tx) (adopt func(), err error) {
	q, adopt := dbq.New(tx), func() {}
	enabled, err := q.KeyringEnabled(ctx)
	if err != nil {
		return nil, err
	}
	var active []dbq.KeyringKey
	for _, p := range Purposes {
		row, err := q.KeyringActiveKey(ctx, string(p))
		switch {
		case err == nil:
			active = append(active, row)
		case !errors.Is(err, pgx.ErrNoRows):
			return nil, err
		case enabled && p != PurposePhoto:
			return nil, configError("Keyring is enabled but the active %s key is missing", p)
		}
	}
	if len(active) == 0 {
		return adopt, nil
	}
	var root []byte
	if d.usesOpenBao() {
		stored, err := q.KeyringRootKEK(ctx)
		if err != nil && !errors.Is(err, pgx.ErrNoRows) {
			return nil, err
		}
		if stored.RootKekWrapped == "" {
			return nil, fmt.Errorf("%w：備份沒有 OpenBao 包裝的 root KEK", ErrRootKEKMismatch)
		}
		c, err := d.openBaoConfig()
		if err != nil {
			return nil, err
		}
		if root, err = d.decryptRoot(ctx, c, stored.RootKekWrapped); err != nil {
			return nil, err
		}
		adopt = func() {
			d.mu.Lock()
			defer d.mu.Unlock()
			d.baoRoot = root
		}
	} else if root, err = d.rootKEK(); err != nil {
		return nil, err
	}
	if root == nil {
		if !enabled { // 沒有啟用金鑰環也沒有設定 root KEK，不會用到這些金鑰
			return adopt, nil
		}
		return nil, fmt.Errorf("%w：沒有設定 KEYRING_ROOT_KEK", ErrRootKEKMismatch)
	}
	for _, row := range active {
		secret, err := UnwrapPurposeKey(WrappedKey{IV: row.WrapIv, Tag: row.WrapTag, Ciphertext: row.WrappedKey}, root, row.Purpose, row.Kid)
		if err != nil {
			return nil, fmt.Errorf("%w：%s 金鑰 %s", ErrRootKEKMismatch, row.Purpose, row.Kid)
		}
		clear(secret)
	}
	return adopt, nil
}
