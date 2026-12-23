package keyring

import (
	"errors"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// copyKeyring 把 from 的金鑰環搬到 to，代表還原了 from 的備份。verify 在提交之前執行。
func copyKeyring(t *testing.T, from, to *store.Store, verify func(tx pgx.Tx) error) error {
	t.Helper()
	return to.InTx(t.Context(), func(tx pgx.Tx) error {
		for _, table := range []string{"keyring_keys", "keyring_control"} {
			rows := testdb.One[string](t, from, "SELECT coalesce(json_agg(x), '[]')::text FROM "+table+" x")
			for _, sql := range []string{"DELETE FROM " + table, "INSERT INTO " + table + " SELECT * FROM json_populate_recordset(NULL::" + table + ", $1::json)"} {
				var err error
				if sql[0] == 'D' {
					_, err = tx.Exec(t.Context(), sql)
				} else {
					_, err = tx.Exec(t.Context(), sql, rows)
				}
				if err != nil {
					return err
				}
			}
		}
		return verify(tx)
	})
}

// 備份來自另一個使用同一把 Transit 金鑰的資料庫：包裝的密文不同，要改用備份的 root KEK。
func TestVerifyRestoredWithOpenBao(t *testing.T) {
	bao := newBao(t)
	old, now := testdb.New(t), testdb.New(t)
	source, target := process(old, bao.vars()), process(now, bao.vars())
	for _, d := range []*DB{source, target} {
		if on, err := d.Initialize(t.Context()); err != nil || !on {
			t.Fatal(on, err)
		}
	}
	want, _, err := source.Active(t.Context(), PurposeJWT)
	if err != nil {
		t.Fatal(err)
	}
	var adopt func()
	if err := copyKeyring(t, old, now, func(tx pgx.Tx) (err error) { adopt, err = target.VerifyRestored(t.Context(), tx); return err }); err != nil {
		t.Fatal(err)
	}
	adopt()
	target.ClearCache()
	if got, _, err := target.Active(t.Context(), PurposeJWT); err != nil || got.KID != want.KID || string(got.Secret) != string(want.Secret) {
		t.Errorf("還原後不能使用備份的金鑰：%v", err)
	}

	// 備份沒有包裝的 root KEK，或 OpenBao 解不開，都要在提交前失敗。
	testdb.Exec(t, old, "UPDATE keyring_control SET root_kek_wrapped = ''")
	verify := func(tx pgx.Tx) error { _, err := target.VerifyRestored(t.Context(), tx); return err }
	if err := copyKeyring(t, old, now, verify); !errors.Is(err, ErrRootKEKMismatch) {
		t.Errorf("沒有密文：%v", err)
	}
	testdb.Exec(t, old, "UPDATE keyring_control SET root_kek_wrapped = 'vault:v1:unknown'")
	if err := copyKeyring(t, old, now, verify); err == nil {
		t.Error("OpenBao 解不開的密文應失敗")
	}
	if got, _, err := target.Active(t.Context(), PurposeJWT); err != nil || got.KID != want.KID {
		t.Error("失敗後原本的金鑰要能繼續使用：", err)
	}
}
