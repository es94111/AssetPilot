package keyrotation

import (
	"fmt"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/attachments"
	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
	"github.com/es94111/AssetPilot/server/internal/webhooks"
)

// once 讓 fn 在第一次讀到指定的金鑰時執行。這時舊內容已經讀進記憶體，還沒寫回去。
func (r *replica) once(kid string, fn func()) {
	done := false
	r.ring.before = func(got string) {
		if got == kid && !done {
			done = true
			fn()
		}
	}
	r.t.Cleanup(func() {
		if !done {
			r.t.Error("沒有走到要插入動作的位置")
		}
	})
}

// killAt 讓資料庫在寫入這一列時切斷連線，和資料庫主機斷電時一樣，寫到一半的交易會消失。
func killAt(t *testing.T, s *store.Store, table, column, id string) (repair func()) {
	t.Helper()
	testdb.Exec(t, s, `CREATE FUNCTION public.test_power_cut() RETURNS trigger LANGUAGE plpgsql AS
		'BEGIN PERFORM pg_terminate_backend(pg_backend_pid()); RETURN NEW; END'`)
	testdb.Exec(t, s, fmt.Sprintf(`CREATE TRIGGER test_power_cut BEFORE UPDATE ON %s FOR EACH ROW WHEN (OLD.%s = '%s')
		EXECUTE FUNCTION public.test_power_cut()`, table, column, id))
	return func() { testdb.Exec(t, s, "DROP TRIGGER test_power_cut ON "+table) }
}

// 第二批寫到一半時斷線：那一批全部沒做，前一批保留，接上後從那一批繼續。
func TestPowerCutHalfway(t *testing.T) {
	for p, target := range map[keyring.Purpose][3]string{
		keyring.PurposeAPIToken: {"webhook_subscriptions", "id", "w0150"},
		keyring.PurposePhoto:    {"user_photo_keys", "user_id", "p0150"},
	} {
		t.Run(string(p), func(t *testing.T) {
			t.Parallel()
			s := testdb.New(t)
			r := start(t, s, newVars())
			want := r.fill(230)
			repair := killAt(t, s, target[0], target[1], target[2])
			id := r.begun(p)
			_, err := r.Run(t.Context(), id, nil, nil)
			if !hasCode(err, "ROTATION_BATCH_FAILED") || !transient(err) {
				t.Fatalf("斷線應該是可以重試的錯誤：%v", err)
			}
			job := r.job(id)
			if job.Status != paused || job.ScannedCount != 100 || job.ReencryptedCount != 100 || job.LastErrorCode == "" {
				t.Fatalf("斷線後得到 %+v", job)
			}
			if left := must(r.Preview(t.Context(), p))(t); left.Rows != 130 {
				t.Errorf("寫到一半的那一批要全部還原，還有 %d 筆", left.Rows)
			}
			r.readable(want)
			repair()
			next := start(t, s, newerVars(r))
			if got := must(next.Run(t.Context(), id, nil, nil))(t); got.Status != completed || got.Scanned != 230 || got.Reencrypted != 230 {
				t.Errorf("接續後得到 %+v", got)
			}
			next.readable(want)
		})
	}
}

// 讀出舊密文之後、寫回之前，資料被換掉。新的內容要留下來，也要改用新金鑰。
// 對照組拿掉「內容和讀到的相同」這個條件，新的內容就會被舊的蓋掉。
func TestChangedWhileRotating(t *testing.T) {
	for _, protected := range []bool{false, true} {
		name := "不比對舊內容的對照組"
		if protected {
			name = "比對舊內容"
		}
		t.Run("Webhook "+name, func(t *testing.T) {
			t.Parallel()
			s := testdb.New(t)
			r := start(t, s, newVars())
			want := r.fill(5)
			if !protected {
				r.without("AND secret_encrypted = $3", "AND $3::text IS NOT NULL")
			}
			old := must(r.Preview(t.Context(), keyring.PurposeAPIToken))(t).ActiveKID
			id := r.begun(keyring.PurposeAPIToken)
			// 另一個還拿著舊金鑰的請求，在啟用之後才把新密鑰寫進來。
			key := must(r.ring.DB.ByID(t.Context(), keyring.PurposeAPIToken, old))(t)
			const fresh = "whsec_the-user-just-changed-this"
			payload := must(keyring.EncryptVersionedSecret(fresh, key.Secret, keyring.PurposeAPIToken, old))(t)
			r.once(old, func() {
				testdb.Exec(t, s, "UPDATE webhook_subscriptions SET secret_encrypted = $1, secret_prefix = $2 WHERE id = 'w0003'", payload, fresh[:12])
			})
			got := must(r.Run(t.Context(), id, nil, nil))(t)
			now := must(webhooks.DecryptSecret(t.Context(), r.d, testdb.One[string](t, s, "SELECT secret_encrypted FROM webhook_subscriptions WHERE id = 'w0003'")))(t)
			if !protected {
				if now == fresh {
					t.Error("對照組沒有重現遺失，這個測試抓不到問題")
				}
				return
			}
			want.webhooks["w0003"] = fresh
			r.readable(want)
			if left := must(r.Preview(t.Context(), keyring.PurposeAPIToken))(t); left.Rows != 0 || got.Status != completed || got.Reencrypted != 5 {
				t.Errorf("新的內容也要改用新金鑰，還剩 %d 筆，%+v", left.Rows, got)
			}
		})
		t.Run("照片 "+name, func(t *testing.T) {
			t.Parallel()
			s := testdb.New(t)
			r := start(t, s, newVars())
			want := r.fill(5)
			if !protected {
				r.without("AND wrapped_dek = $7", "AND $7::text IS NOT NULL") // Node 只比對 key_id
			}
			old := must(r.Preview(t.Context(), keyring.PurposePhoto))(t).ActiveKID
			id := r.begun(keyring.PurposePhoto)
			key := must(r.ring.DB.ByID(t.Context(), keyring.PurposePhoto, old))(t)
			dek := keyring.NewDEK()
			w := must(keyring.WrapDEK(key.Secret, dek))(t)
			r.once(old, func() { // p0002 刪掉照片金鑰後重新建立，用的還是同一把舊金鑰
				testdb.Exec(t, s, "UPDATE user_photo_keys SET wrapped_dek = $1, iv = $2, tag = $3 WHERE user_id = 'p0002'", w.Wrapped, w.IV, w.Tag)
			})
			want.photos["p0002"], want.files["p0002"] = "新照片", must(keyring.EncryptPhoto(dek, []byte("新照片")))(t)
			_ = must(r.Run(t.Context(), id, nil, nil))(t)
			_, err := attachments.From(r.d).DecryptPhoto(t.Context(), "p0002", want.files["p0002"])
			if !protected {
				if err == nil {
					t.Error("對照組沒有重現遺失，這個測試抓不到問題")
				}
				return
			}
			r.readable(want)
			if left := must(r.Preview(t.Context(), keyring.PurposePhoto))(t); left.Rows != 0 {
				t.Errorf("還有 %d 筆沒有改用新金鑰", left.Rows)
			}
		})
	}
}

// 途中被刪除的資料不能又跑回來。
func TestDeletedWhileRotating(t *testing.T) {
	s := testdb.New(t)
	r := start(t, s, newVars())
	want := r.fill(5)
	old := must(r.Preview(t.Context(), keyring.PurposeAPIToken))(t).ActiveKID
	id := r.begun(keyring.PurposeAPIToken)
	r.once(old, func() { testdb.Exec(t, s, "DELETE FROM webhook_subscriptions WHERE id = 'w0003'") })
	if got := must(r.Run(t.Context(), id, nil, nil))(t); got.Status != completed || got.Reencrypted != 4 {
		t.Errorf("得到 %+v", got)
	}
	delete(want.webhooks, "w0003")
	r.readable(want)
}

// 一個執行個體讀完一批還沒寫入時，另一個執行個體把整個輪替做完。
func TestTwoReplicasOnTheSameBatch(t *testing.T) {
	s := testdb.New(t)
	a := start(t, s, newVars())
	want := a.fill(230)
	b := start(t, s, newerVars(a))
	id := a.begun(keyring.PurposeAPIToken)
	a.once(a.job(id).FromKid, func() {
		if got := must(b.Run(t.Context(), id, nil, nil))(t); got.Status != completed {
			t.Errorf("另一個執行個體得到 %+v", got)
		}
	})
	got := must(a.Run(t.Context(), id, nil, nil))(t)
	if got.Status != completed || got.Scanned != 230 || got.Reencrypted != 230 {
		t.Errorf("同一批不能重複計算：%+v", got)
	}
	a.readable(want)
	b.readable(want)
}

// 輪替途中上傳第一張照片、新增 Webhook，都直接用新金鑰，做完後一筆不漏。
func TestNewDataWhileRotating(t *testing.T) {
	s := testdb.New(t)
	r := start(t, s, newVars())
	want := r.fill(5)
	id := r.begun(keyring.PurposePhoto)
	job := r.job(id)
	r.once(job.FromKid, func() {
		want.photos["p0001a"] = "輪替中的照片"
		want.files["p0001a"] = must(attachments.From(r.d).EncryptPhoto(t.Context(), "p0001a", []byte("輪替中的照片")))(t)
	})
	_ = must(r.Run(t.Context(), id, nil, nil))(t)
	if kid := testdb.One[string](t, s, "SELECT key_id FROM user_photo_keys WHERE user_id = 'p0001a'"); kid != job.ToKid {
		t.Errorf("新的照片金鑰用了 %s", kid)
	}
	r.readable(want)
}

// 20 個執行個體同時準備輪替，只有一個成功，其他都得到「正在進行」。
// 對照組讓鎖失去作用，其他人會撞到資料庫的唯一索引。
func TestPrepareOnce(t *testing.T) {
	for _, locked := range []bool{false, true} {
		name := "不上鎖的對照組"
		if locked {
			name = "上鎖"
		}
		t.Run(name, func(t *testing.T) {
			s := testdb.NewSize(t, testdb.Workers+2)
			r := start(t, s, newVars())
			if !locked {
				testdb.Exec(t, s, `CREATE FUNCTION public.pg_try_advisory_xact_lock(bigint) RETURNS boolean LANGUAGE sql AS 'SELECT true'`)
				testdb.Exec(t, s, `DO $$ BEGIN EXECUTE format('ALTER DATABASE %I SET search_path = public, pg_catalog', current_database()); END $$`)
				s.Pool.Reset()
			}
			testdb.Warm(t, s, testdb.Workers)
			errs := make([]error, testdb.Workers)
			testdb.Held(t, s, "keyring_keys", func(i int) { _, errs[i] = r.Prepare(t.Context(), keyring.PurposePhoto) })
			created, refused, broken := 0, 0, 0
			for _, err := range errs {
				switch {
				case err == nil:
					created++
				case hasCode(err, "ROTATION_BUSY", "ROTATION_IN_PROGRESS"):
					refused++
				case store.IsUnique(err):
					broken++
				default:
					t.Error(err)
				}
			}
			t.Logf("上鎖=%v：成功 %d，正在進行 %d，撞到索引 %d", locked, created, refused, broken)
			if created != 1 || testdb.One[int](t, s, "SELECT count(*) FROM keyring_rotations") != 1 {
				t.Errorf("建立了 %d 次輪替", created)
			}
			if locked && broken != 0 || !locked && broken == 0 {
				t.Errorf("撞到索引 %d 次", broken)
			}
		})
	}
}
