package keyring

import (
	"bytes"
	"context"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// seedTx 執行正式的交易內容，在檢查與寫入之間停 20 毫秒。對照組只拿掉鎖。
type seedTx struct {
	pgx.Tx
	lock bool
}

func (tx seedTx) Exec(ctx context.Context, sql string, args ...any) (pgconn.CommandTag, error) {
	if !tx.lock && strings.Contains(sql, "pg_advisory_xact_lock") {
		return pgconn.CommandTag{}, nil
	}
	return tx.Tx.Exec(ctx, sql, args...)
}

func (tx seedTx) QueryRow(ctx context.Context, sql string, args ...any) pgx.Row {
	return slowRow{tx.Tx.QueryRow(ctx, sql, args...)}
}

type slowRow struct{ pgx.Row }

func (r slowRow) Scan(dest ...any) error {
	err := r.Row.Scan(dest...)
	time.Sleep(20 * time.Millisecond)
	return err
}

func lockCases(t *testing.T, run func(*testing.T, *store.Store, bool)) {
	for name, lock := range map[string]bool{"unlocked": false, "locked": true} {
		t.Run(name, func(t *testing.T) {
			s := testdb.NewSize(t, testdb.Workers)
			// 唯一索引會把重複寫入變成錯誤。兩組都拿掉，才看得出是鎖在發揮作用。
			testdb.Exec(t, s, "DROP INDEX idx_keyring_one_active, idx_keyring_one_legacy_non_photo")
			testdb.Warm(t, s, testdb.Workers)
			run(t, s, lock)
		})
	}
}

// 上鎖時每一種只有一把，對照組必須重現重複。
func checkCount(t *testing.T, s *store.Store, lock bool, where string) {
	t.Helper()
	n := count(t, s, where)
	t.Logf("上鎖=%v，%s：%d 把", lock, where, n)
	if lock && n != 1 {
		t.Errorf("上鎖後應只有 1 把，得到 %d", n)
	}
	if !lock && n < 2 {
		t.Error("對照組沒有重現重複的金鑰，這個測試抓不到問題")
	}
}

// CON-14：20 個程序同時第一次啟動。
func TestConcurrentSeed(t *testing.T) {
	lockCases(t, func(t *testing.T, s *store.Store, lock bool) {
		env := newVars().with(vars{"PHOTO_MASTER_KEY": b64(randomKey()), "PHOTO_MASTER_KEY_OLD": b64(randomKey())})
		root, err := ParseRootKEK(env["KEYRING_ROOT_KEK"])
		if err != nil {
			t.Fatal(err)
		}
		testdb.Together(testdb.Workers, func(int) {
			d := process(s, env)
			if err := s.InTx(t.Context(), func(tx pgx.Tx) error { return d.seed(t.Context(), seedTx{tx, lock}, root, true) }); err != nil {
				t.Error(err)
			}
		})
		for _, p := range Purposes {
			checkCount(t, s, lock, "status = 'active' AND purpose = '"+string(p)+"'")
		}
		checkCount(t, s, lock, "status = 'previous' AND purpose = 'photo'")
	})
}

// 啟用後才設定照片金鑰，20 個請求同時第一次使用。
func TestConcurrentPhotoSeed(t *testing.T) {
	lockCases(t, func(t *testing.T, s *store.Store, lock bool) {
		env := newVars()
		root, err := ParseRootKEK(env["KEYRING_ROOT_KEK"])
		if err != nil {
			t.Fatal(err)
		}
		d, secret := process(s, env), randomKey()
		testdb.Together(testdb.Workers, func(int) {
			if err := s.InTx(t.Context(), func(tx pgx.Tx) error {
				_, err := d.seedPhoto(t.Context(), seedTx{tx, lock}, secret, root)
				return err
			}); err != nil {
				t.Error(err)
			}
		})
		checkCount(t, s, lock, "status = 'active' AND purpose = 'photo'")
	})
}

// 用正式的入口與索引再跑一次：20 個程序都要成功，而且拿到同一組金鑰。
func TestConcurrentStart(t *testing.T) {
	s := testdb.NewSize(t, testdb.Workers)
	testdb.Warm(t, s, testdb.Workers)
	env, photo := newVars(), randomKey()
	ring := make([]*DB, testdb.Workers)
	testdb.Together(testdb.Workers, func(i int) {
		ring[i] = process(s, env.with(vars{"PHOTO_MASTER_KEY": b64(photo)}))
		if on, err := ring[i].Initialize(t.Context()); !on || err != nil {
			t.Errorf("第 %d 個程序：%v %v", i, on, err)
		}
	})
	if n := count(t, s, "status = 'active'"); n != 3 || count(t, s, "true") != 3 {
		t.Fatalf("應有 3 把，得到 %d", n)
	}
	want := active(t, ring[0], PurposeJWT)
	for _, d := range ring {
		if got := active(t, d, PurposeJWT); got.KID != want.KID || !bytes.Equal(got.Secret, want.Secret) {
			t.Fatal("各程序的金鑰不同")
		}
	}

	testdb.Exec(t, s, "DELETE FROM keyring_keys WHERE purpose = 'photo'")
	none := start(t, s, env)
	if _, ok, err := none.Active(t.Context(), PurposePhoto); ok || err != nil {
		t.Fatalf("沒有設定照片金鑰時應回報沒有：%v %v", ok, err)
	}
	kids := make([]string, testdb.Workers)
	testdb.Together(testdb.Workers, func(i int) {
		key, ok, err := ring[i/2].Active(t.Context(), PurposePhoto) // 每個程序兩個請求
		if !ok || err != nil || !bytes.Equal(key.Secret, photo) {
			t.Errorf("首次寫入照片金鑰失敗：%v %v", ok, err)
		}
		kids[i] = key.KID
	})
	for _, kid := range kids {
		if kid != kids[0] {
			t.Fatal("首次寫入產生了不同的照片金鑰")
		}
	}
}
