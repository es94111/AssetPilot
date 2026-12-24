package keyrotation

import (
	"context"
	"errors"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 對應 Node 的「manual key rotation previews, prepares, migrates, resumes, and rolls back without losing decryptability」。
func TestRotationKeepsEverythingReadable(t *testing.T) {
	for _, p := range []keyring.Purpose{keyring.PurposeAPIToken, keyring.PurposePhoto} {
		t.Run(string(p), func(t *testing.T) {
			t.Parallel()
			s := testdb.New(t)
			r := start(t, s, newVars())
			want := r.fill(230) // 超過兩批
			ctx := t.Context()
			before := must(r.Preview(ctx, p))(t)
			if before.Rows == 0 || before.ActiveKID == "" {
				t.Fatalf("預覽得到 %+v", before)
			}
			id := must(r.Prepare(ctx, p))(t)
			job := r.job(id)
			if job.Status != prepared || job.FromKid != before.ActiveKID || must(r.Preview(ctx, p))(t).ActiveKID != before.ActiveKID {
				t.Fatalf("準備階段不能換掉使用中的金鑰：%+v", job)
			}
			_, err := r.Prepare(ctx, p)
			wantCode(t, err, "ROTATION_IN_PROGRESS")
			_, err = r.Run(ctx, id, nil, nil)
			wantCode(t, err, "ROTATION_NOT_RESUMABLE")
			wantCode(t, r.Rollback(ctx, id), "ROTATION_NOT_ROLLBACKABLE")
			wantCode(t, r.Activate(ctx, id, false), "READINESS_NOT_CONFIRMED")
			ok(t, r.Activate(ctx, id, true))
			wantCode(t, r.Activate(ctx, id, true), "ROTATION_NOT_PREPARED")
			r.readable(want)

			var steps []int64
			got := must(r.Run(ctx, id, func(p Progress) { steps = append(steps, p.Scanned) }, nil))(t)
			// 最後一次的進度由回傳值回報。
			if got.Status != completed || got.Scanned != 230 || got.Reencrypted != 230 || len(steps) != 3 || steps[0] != 100 || steps[2] != 230 {
				t.Fatalf("得到 %+v，每批 %v", got, steps)
			}
			if left := must(r.Preview(ctx, p))(t); left.Rows != 0 || left.ActiveKID != job.ToKid {
				t.Errorf("做完後還剩 %+v", left)
			}
			r.readable(want)
			start(t, s, vars{"KEYRING_ROOT_KEK": r.d.Env.Get("KEYRING_ROOT_KEK")}).readable(want) // 重新啟動，舊的環境變數都拿掉

			ok(t, r.Rollback(ctx, id))
			ok(t, r.Rollback(ctx, id)) // 再做一次沒有影響
			if now := must(r.Preview(ctx, p))(t); now.ActiveKID != before.ActiveKID || r.job(id).Status != rolledBack {
				t.Errorf("回復後得到 %+v", now)
			}
			r.readable(want)
			_, err = r.Run(ctx, id, nil, nil)
			wantCode(t, err, "ROTATION_NOT_RESUMABLE")

			// 回復之後再輪替一次，兩代金鑰的資料都要收進來。
			again := r.begun(p)
			if got := must(r.Run(ctx, again, nil, nil))(t); got.Reencrypted != 230 {
				t.Errorf("再輪替一次得到 %+v", got)
			}
			r.readable(want)
			ok(t, r.Rollback(ctx, id)) // 已經回復過，不會動到新的輪替
		})
	}
}

func TestRotationRefusals(t *testing.T) {
	s := testdb.New(t)
	r := start(t, s, newVars())
	ctx := t.Context()
	_, err := r.Progress(ctx, "none")
	wantCode(t, err, "ROTATION_NOT_FOUND")
	wantCode(t, r.Rollback(ctx, "none"), "ROTATION_NOT_FOUND")
	wantCode(t, r.Activate(ctx, "none", true), "ROTATION_NOT_PREPARED")

	// 準備好之後使用中的金鑰被換掉，不能啟用。
	id := must(r.Prepare(ctx, keyring.PurposeJWT))(t)
	testdb.Exec(t, s, "UPDATE keyring_rotations SET from_kid = 'k_somebody-else' WHERE id = $1", id)
	wantCode(t, r.Activate(ctx, id, true), "ACTIVE_KEY_CHANGED")
	testdb.Exec(t, s, "UPDATE keyring_rotations SET from_kid = (SELECT kid FROM keyring_keys WHERE purpose = 'jwt' AND status = 'active') WHERE id = $1", id)
	testdb.Exec(t, s, "DELETE FROM keyring_keys WHERE status = 'pending'")
	wantCode(t, r.Activate(ctx, id, true), "PENDING_KEY_MISSING")
	if n := testdb.One[int](t, s, "SELECT count(*) FROM keyring_keys WHERE purpose = 'jwt' AND status = 'active'"); n != 1 {
		t.Errorf("啟用失敗後使用中的金鑰有 %d 把", n)
	}

	r.d.Keys = keyring.Static{} // 沒有啟用金鑰環
	_, err = r.Prepare(ctx, keyring.PurposeJWT)
	wantCode(t, err, "KEYRING_DISABLED")
}

// 解不開或內容不對的資料要停下來，不能覆寫，也不能跳過。
func TestBadDataStopsTheRotation(t *testing.T) {
	cases := map[string]struct {
		purpose keyring.Purpose
		damage  string
		code    string
	}{
		"Webhook 內容損毀": {keyring.PurposeAPIToken, "UPDATE webhook_subscriptions SET secret_encrypted = 'broken' WHERE id = 'w0004'", "ROTATION_BATCH_FAILED"},
		"Webhook 開頭不符": {keyring.PurposeAPIToken, "UPDATE webhook_subscriptions SET secret_prefix = 'whsec_other' WHERE id = 'w0004'", "SECRET_VALIDATION_FAILED"},
		"照片金鑰屬於別的主金鑰":  {keyring.PurposePhoto, "UPDATE user_photo_keys SET tag = (SELECT tag FROM user_photo_keys WHERE user_id = 'p0001') WHERE user_id = 'p0000'", "DEK_UNWRAP_FAILED"},
	}
	for name, c := range cases {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			s := testdb.New(t)
			r := start(t, s, newVars())
			r.fill(6)
			testdb.Exec(t, s, c.damage)
			const dump = `SELECT (SELECT string_agg(secret_encrypted, ',' ORDER BY id) FROM webhook_subscriptions) ||
				(SELECT string_agg(wrapped_dek || key_id, ',' ORDER BY user_id) FROM user_photo_keys)`
			before := testdb.One[string](t, s, dump)
			id := r.begun(c.purpose)
			_, err := r.Run(t.Context(), id, nil, nil)
			wantCode(t, err, c.code)
			if job := r.job(id); job.Status != paused || job.LastErrorCode != c.code || job.ScannedCount != 0 {
				t.Errorf("失敗後得到 %+v", job)
			}
			if testdb.One[string](t, s, dump) != before {
				t.Error("失敗的那一批不能留下任何修改")
			}
			if transient(err) {
				t.Error("資料壞掉不是暫時的錯誤")
			}
		})
	}
}

// 停止訊號到達時保持「執行中」，不記成失敗。
func TestCancelKeepsRunning(t *testing.T) {
	s := testdb.New(t)
	r := start(t, s, newVars())
	want := r.fill(150)
	id := r.begun(keyring.PurposeAPIToken)
	ctx, cancel := context.WithCancel(t.Context())
	_, err := r.Run(ctx, id, func(Progress) { cancel() }, nil)
	if !errors.Is(err, context.Canceled) {
		t.Fatalf("得到 %v", err)
	}
	if job := r.job(id); job.Status != running || job.ScannedCount != 100 || job.LastErrorCode != "" {
		t.Fatalf("停止後得到 %+v", job)
	}
	r.readable(want)
	next := start(t, s, newerVars(r))
	if got := must(next.Run(t.Context(), id, nil, nil))(t); got.Status != completed || got.Scanned != 150 || got.Reencrypted != 150 {
		t.Errorf("下次啟動接著做得到 %+v", got)
	}
	next.readable(want)
}

// newerVars 是同一個部署重新啟動時的設定。
func newerVars(r *replica) vars {
	return vars{"KEYRING_ENABLE": "true", "KEYRING_ROOT_KEK": r.d.Env.Get("KEYRING_ROOT_KEK")}
}
