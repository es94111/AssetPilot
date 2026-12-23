package keyrotation

import (
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const photo = keyring.PurposePhoto

// enable 開啟一種用途的自動輪替，現在就到期。
func (r *replica) enable(p keyring.Purpose, replicas int) {
	r.t.Helper()
	testdb.Exec(r.t, r.d.Store, "UPDATE keyring_rotation_settings SET expected_instance_count = $1", replicas)
	testdb.Exec(r.t, r.d.Store, "UPDATE keyring_rotation_schedules SET enabled = 1, interval_days = 90, next_run_at = $2 WHERE purpose = $1", p, r.now.Load())
}

func rotations(t *testing.T, s *store.Store) string {
	t.Helper()
	return testdb.One[string](t, s, "SELECT coalesce(string_agg(status, ',' ORDER BY created_at, id), '') FROM keyring_rotations")
}

func audits(t *testing.T, s *store.Store) string {
	t.Helper()
	return testdb.One[string](t, s, `SELECT coalesce(string_agg(action || ':' || result || ':' || (metadata::json->>'error_code'), ',' ORDER BY "timestamp", id), '')
		FROM data_operation_audit_log WHERE user_id = 'system' AND role = 'system' AND is_admin_operation = 1`)
}

func TestScheduledRotation(t *testing.T) {
	s := testdb.New(t)
	r := start(t, s, newVars())
	want := r.fill(130)
	ok(t, r.Tick(t.Context()))
	if got := rotations(t, s); got != "" {
		t.Fatalf("沒有開啟時不能輪替：%s", got)
	}
	r.enable(photo, 1)
	r.pass(-time.Minute)
	ok(t, r.Tick(t.Context()))
	if got := rotations(t, s); got != "" {
		t.Fatalf("還沒到期不能輪替：%s", got)
	}
	r.pass(time.Minute)
	ok(t, r.Tick(t.Context()))
	at := r.now.Load()
	row := r.schedule(photo)
	if rotations(t, s) != completed || row.LastCompletedAt != at || row.NextRunAt != at+90*day.Milliseconds() || row.LastStartedAt != at || row.LastRotationID == "" {
		t.Fatalf("得到 %s %+v", rotations(t, s), row)
	}
	if got := audits(t, s); got != "keyring.rotation.completed:success:" {
		t.Errorf("稽核 %s", got)
	}
	r.readable(want)
	ok(t, r.Tick(t.Context()))
	r.pass(90*day - time.Second)
	ok(t, r.Tick(t.Context()))
	if rotations(t, s) != completed {
		t.Error("下一次到期前不能再輪替")
	}
	r.pass(time.Second)
	ok(t, r.Tick(t.Context()))
	if got := rotations(t, s); got != "completed,completed" {
		t.Errorf("到期後得到 %s", got)
	}
	r.readable(want)
}

// 有任何一個執行個體讀不到新金鑰、還沒回報，或看得到的不夠多，都不能啟用。
func TestActivationWaitsForEveryReplica(t *testing.T) {
	report := func(t *testing.T, s *store.Store, id string, ready int, at int64) {
		t.Helper()
		testdb.Exec(t, s, `INSERT INTO keyring_rotation_readiness (instance_id, purpose, kid, ready, checked_at)
			SELECT $1, purpose, to_kid, $2, $3 FROM keyring_rotations`, id, ready, at)
	}
	beat := func(t *testing.T, s *store.Store, id string, at int64) {
		t.Helper()
		testdb.Exec(t, s, "INSERT INTO keyring_rotation_instances VALUES ($1, 1, $2, 1, 1)", id, at)
	}
	setup := func(t *testing.T, replicas int) (*replica, *store.Store) {
		t.Parallel()
		s := testdb.New(t)
		r := start(t, s, newVars())
		r.fill(3)
		r.enable(photo, replicas)
		return r, s
	}
	// 每一輪之後都確認新金鑰沒有被啟用。
	tick := func(t *testing.T, r *replica, s *store.Store, want string) {
		t.Helper()
		ok(t, r.Tick(t.Context()))
		if got := rotations(t, s) + " " + r.schedule(photo).LastErrorCode; got != want {
			t.Fatalf("得到 %q，應為 %q", got, want)
		}
	}
	t.Run("數量不夠，等兩分鐘後暫停", func(t *testing.T) {
		r, s := setup(t, 2)
		tick(t, r, s, "prepared ")
		r.pass(readinessGrace - time.Second)
		tick(t, r, s, "prepared ")
		r.pass(time.Second)
		tick(t, r, s, "prepared REPLICA_READINESS_INCOMPLETE")
		if r.schedule(photo).Paused != 1 || audits(t, s) != "keyring.rotation.paused:failure:REPLICA_READINESS_INCOMPLETE" {
			t.Errorf("稽核 %s", audits(t, s))
		}
		// 第二個執行個體上線，管理員按下繼續。
		beat(t, s, "other", r.now.Load())
		report(t, s, "other", 1, r.now.Load())
		ok(t, r.setPaused(t.Context(), string(photo), false, "admin"))
		tick(t, r, s, "completed ")
	})
	t.Run("有一個還沒回報", func(t *testing.T) {
		r, s := setup(t, 1)
		beat(t, s, "node", r.now.Load())
		tick(t, r, s, "prepared ")
		report(t, s, "node", 1, r.now.Load())
		tick(t, r, s, "completed ")
	})
	t.Run("有一個讀不到，立刻暫停", func(t *testing.T) {
		r, s := setup(t, 1)
		beat(t, s, "node", r.now.Load())
		ok(t, r.Heartbeat(t.Context()))
		_ = must(r.Prepare(t.Context(), photo))(t)
		report(t, s, "node", 0, r.now.Load())
		tick(t, r, s, "prepared REPLICA_READINESS_FAILED")
	})
	t.Run("兩分鐘沒有心跳就不算", func(t *testing.T) {
		r, s := setup(t, 1)
		beat(t, s, "gone", r.now.Load()-heartbeatTTL.Milliseconds()-1)
		tick(t, r, s, "completed ")
	})
}

// 輪替交給 Go 之後，後面的 Node 不再回報心跳，所以不能啟用新金鑰。拿掉 LEGACY_URL 後自動繼續。
func TestNoNewKeyWhileNodeIsBehind(t *testing.T) {
	s := testdb.New(t)
	env := newVars()
	env["LEGACY_URL"], env["ASSETPILOT_GO_JOBS"] = "http://127.0.0.1:3001", "keyring"
	front := start(t, s, env)
	want := front.fill(130)
	front.enable(photo, 1)
	ok(t, front.Tick(t.Context()))
	if rotations(t, s) != "" || front.schedule(photo).Paused != 0 {
		t.Fatalf("過渡期不能建立新金鑰：%s", rotations(t, s))
	}

	// 輪替由另一個執行個體執行，看到這裡回報還沒準備好就會停下來。
	delete(env, "LEGACY_URL")
	other := start(t, s, env)
	id := must(other.Prepare(t.Context(), photo))(t)
	ok(t, front.Heartbeat(t.Context()))
	if got := testdb.One[string](t, s, "SELECT ready || error_code FROM keyring_rotation_readiness"); got != "0NODE_STILL_RUNNING" {
		t.Errorf("心跳回報 %s", got)
	}
	ok(t, front.Tick(t.Context()))
	if front.job(id).Status != prepared || front.schedule(photo).Paused != 0 {
		t.Error("過渡期遇到準備好的輪替要原樣留著")
	}
	ok(t, other.Tick(t.Context()))
	if other.job(id).Status != prepared || other.schedule(photo).LastErrorCode != "REPLICA_READINESS_FAILED" {
		t.Errorf("得到 %+v", other.schedule(photo))
	}

	// 已經啟用的可以繼續重新加密。
	ok(t, other.Activate(t.Context(), id, true))
	ok(t, other.setPaused(t.Context(), string(photo), false, "admin"))
	ok(t, front.Tick(t.Context()))
	if front.job(id).Status != completed {
		t.Errorf("得到 %+v", front.job(id))
	}
	front.readable(want)
}

// 暫時的錯誤等 1、5、15 分鐘後重試，第四次失敗就暫停。重試時從中斷的地方接續。
func TestRetryThenPause(t *testing.T) {
	s := testdb.New(t)
	r := start(t, s, newVars())
	want := r.fill(130)
	r.enable(keyring.PurposeAPIToken, 1)
	repair := killAt(t, s, "webhook_subscriptions", "id", "w0120")
	for i, wait := range retryDelays {
		ok(t, r.Tick(t.Context()))
		row := r.schedule(keyring.PurposeAPIToken)
		if row.RetryCount != int64(i+1) || row.RetryAfter != r.now.Load()+wait.Milliseconds() || row.Paused != 0 || row.LastErrorCode != "ROTATION_BATCH_FAILED" {
			t.Fatalf("第 %d 次失敗得到 %+v", i+1, row)
		}
		r.pass(wait - time.Second)
		ok(t, r.Tick(t.Context()))
		if r.schedule(keyring.PurposeAPIToken).RetryCount != int64(i+1) {
			t.Fatal("還沒到重試時間")
		}
		r.pass(time.Second)
	}
	ok(t, r.Tick(t.Context()))
	row := r.schedule(keyring.PurposeAPIToken)
	if row.Paused != 1 || row.LastErrorCode != "RETRY_LIMIT_EXCEEDED" || row.RetryAfter != 0 || !strings.Contains(audits(t, s), "paused:failure:RETRY_LIMIT_EXCEEDED") {
		t.Fatalf("得到 %+v，稽核 %s", row, audits(t, s))
	}
	r.readable(want)
	repair()
	ok(t, r.Tick(t.Context()))
	if rotations(t, s) != paused {
		t.Error("暫停後不會自己繼續")
	}
	ok(t, r.setPaused(t.Context(), "api-token", false, "admin"))
	ok(t, r.Tick(t.Context()))
	if row := r.schedule(keyring.PurposeAPIToken); rotations(t, s) != completed || row.RetryCount != 0 || row.LastErrorCode != "" {
		t.Errorf("繼續後得到 %s %+v", rotations(t, s), row)
	}
	r.readable(want)
}

// 資料壞掉重試也沒有用，第一次就暫停，而且不影響其他用途。
func TestBadDataPausesOnlyThatPurpose(t *testing.T) {
	s := testdb.New(t)
	r := start(t, s, newVars())
	r.fill(3)
	testdb.Exec(t, s, "UPDATE webhook_subscriptions SET secret_encrypted = 'broken' WHERE id = 'w0001'")
	for _, p := range keyring.Purposes {
		r.enable(p, 1)
	}
	ok(t, r.Tick(t.Context()))
	if row := r.schedule(keyring.PurposeAPIToken); row.Paused != 1 || row.RetryCount != 0 || row.LastErrorCode != "ROTATION_BATCH_FAILED" {
		t.Errorf("得到 %+v", row)
	}
	for _, p := range []keyring.Purpose{keyring.PurposeJWT, photo} {
		if row := r.schedule(p); row.Paused != 0 || row.LastCompletedAt == 0 {
			t.Errorf("%s 不應受影響：%+v", p, row)
		}
	}
}

// 管理員在輪替途中按暫停：做完手上這一批就停，按繼續後接著做。
func TestAdminPausesHalfway(t *testing.T) {
	s := testdb.New(t)
	r := start(t, s, newVars())
	want := r.fill(230)
	r.enable(keyring.PurposeAPIToken, 1)
	id := r.begun(keyring.PurposeAPIToken)
	r.once(r.job(id).FromKid, func() {
		testdb.Exec(t, s, "UPDATE keyring_rotation_schedules SET paused = 1 WHERE purpose = 'api-token'")
	})
	ok(t, r.Tick(t.Context()))
	if job := r.job(id); job.Status != paused || job.ScannedCount != 100 {
		t.Fatalf("暫停後得到 %+v", job)
	}
	r.readable(want)
	r.ring.before = nil
	ok(t, r.setPaused(t.Context(), "api-token", true, "admin"))
	ok(t, r.setPaused(t.Context(), "api-token", false, "admin"))
	ok(t, r.Tick(t.Context()))
	if job := r.job(id); job.Status != completed || job.ScannedCount != 230 {
		t.Errorf("繼續後得到 %+v", job)
	}
	r.readable(want)
}

// 剛做完重新加密就停止，還沒更新排程。下次啟動補上，不會再輪替一次。
func TestCrashBeforeRecordingCompletion(t *testing.T) {
	s := testdb.New(t)
	r := start(t, s, newVars())
	r.enable(photo, 1)
	id := r.begun(photo)
	ok(t, r.pool().RotationScheduleStarted(t.Context(), started(r, id)))
	_ = must(r.Run(t.Context(), id, nil, nil))(t)
	r.pass(time.Hour)
	ok(t, start(t, s, newerVars(r)).Heartbeat(t.Context())) // 另一個執行個體的時間比較早，不影響結果
	ok(t, r.Tick(t.Context()))
	row, job := r.schedule(photo), r.job(id)
	if rotations(t, s) != completed || row.LastCompletedAt != job.CompletedAt || row.NextRunAt != job.CompletedAt+90*day.Milliseconds() {
		t.Errorf("得到 %s %+v", rotations(t, s), row)
	}
}

// 20 個執行個體同時到期，只輪替一次，也只留一筆完成的稽核。
func TestManyReplicasRotateOnce(t *testing.T) {
	s := testdb.NewSize(t, testdb.Workers+2)
	first := start(t, s, newVars())
	want := first.fill(130)
	first.enable(photo, 1)
	replicas := []*replica{first}
	for range testdb.Workers - 1 {
		replicas = append(replicas, start(t, s, newerVars(first)))
	}
	testdb.Warm(t, s, testdb.Workers)
	for range 30 { // 還沒做完的下一輪接手，和正式環境每 30 秒一輪相同
		testdb.Together(testdb.Workers, func(i int) {
			if err := replicas[i].Tick(t.Context()); err != nil {
				t.Error(err)
			}
		})
		if first.schedule(photo).LastCompletedAt != 0 {
			break
		}
	}
	job := first.job(first.schedule(photo).LastRotationID)
	if rotations(t, s) != completed || job.ScannedCount != 130 || job.ReencryptedCount != 130 {
		t.Errorf("得到 %s %+v", rotations(t, s), job)
	}
	if got := audits(t, s); got != "keyring.rotation.completed:success:" {
		t.Errorf("稽核 %s", got)
	}
	first.readable(want)
}
