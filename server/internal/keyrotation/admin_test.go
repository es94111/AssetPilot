package keyrotation

import (
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// blocked 等到有一條連線卡在鎖上，才確定 fn 已經走到要等的地方。
func blocked(t *testing.T, r *replica, fn func() error) (wait func() error) {
	t.Helper()
	done := make(chan error, 1)
	go func() { done <- fn() }()
	for range 500 {
		if testdb.Waiting(t, r.d.Store) > 0 {
			return func() error { return <-done }
		}
		time.Sleep(10 * time.Millisecond)
	}
	t.Fatal("沒有在等鎖")
	return nil
}

// 剛好有一批正在寫入時，管理員按暫停要等它寫完，不能回報失敗。
func TestPauseWaitsForTheBatch(t *testing.T) {
	r := start(t, testdb.New(t), newVars())
	batch := must(r.d.Store.Pool.Begin(t.Context()))(t)
	_ = must(batch.Exec(t.Context(), "SELECT pg_advisory_xact_lock(hashtext($1))", operationsLock))(t)
	wait := blocked(t, r, func() error { return r.setPaused(t.Context(), "photo", true, "admin") })
	ok(t, batch.Commit(t.Context()))
	ok(t, wait())
	if r.schedule(photo).Paused != 1 {
		t.Error("沒有暫停")
	}
}

// 管理員存設定時，輪替剛好做完並排定下一次。排定的時間不能被舊的值蓋掉，否則會立刻再輪替一次。
func TestSettingsKeepTheNewSchedule(t *testing.T) {
	for _, protected := range []bool{false, true} {
		name := "不鎖資料列的對照組"
		if protected {
			name = "鎖住資料列"
		}
		t.Run(name, func(t *testing.T) {
			r := start(t, testdb.New(t), newVars())
			r.enable(photo, 1)
			if !protected {
				r.without("WHERE purpose = $1 FOR UPDATE", "WHERE purpose = $1")
			}
			finishing := must(r.d.Store.Pool.Begin(t.Context()))(t)
			next := r.now.Load() + 90*day.Milliseconds()
			_ = must(finishing.Exec(t.Context(), "UPDATE keyring_rotation_schedules SET next_run_at = $1 WHERE purpose = 'photo'", next))(t)
			wait := blocked(t, r, func() error {
				return r.saveSettings(t.Context(), settingsInput{1, true, []scheduleInput{{"photo", true, 90}, {"jwt", false, 90}, {"api-token", false, 90}}}, "admin")
			})
			ok(t, finishing.Commit(t.Context()))
			ok(t, wait())
			if kept := r.schedule(photo).NextRunAt == next; kept != protected {
				t.Errorf("保留新的時間=%v，應為 %v", kept, protected)
			}
		})
	}
}
