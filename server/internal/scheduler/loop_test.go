package scheduler_test

import (
	"bytes"
	"context"
	"errors"
	"log/slog"
	"strings"
	"sync/atomic"
	"testing"
	"testing/synctest"
	"time"

	"github.com/es94111/AssetPilot/server/internal/scheduler"
)

// 以下都在 synctest 裡執行，時間是假的，不會真的等待，每次結果也相同。

func run(t *testing.T, ready func() error, log *bytes.Buffer, jobs ...scheduler.Job) (stop func()) {
	t.Helper()
	ctx, cancel := context.WithCancel(t.Context())
	done := make(chan struct{})
	s := scheduler.NewTest(slog.New(slog.NewTextHandler(log, nil)), ready, jobs...)
	go func() { s.Run(ctx); close(done) }()
	synctest.Wait()
	return func() { cancel(); <-done }
}

// after 讓時間前進，並等所有工作安靜下來。
func after(d time.Duration) { time.Sleep(d); synctest.Wait() }

func TestIntervals(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		var early, late atomic.Int32
		wake := make(chan struct{}, 1)
		count := func(n *atomic.Int32) func(context.Context) error {
			return func(context.Context) error { n.Add(1); return nil }
		}
		stop := run(t, nil, &bytes.Buffer{},
			scheduler.Job{Name: "a", Every: 30 * time.Second, AtStart: true, Wake: wake, Run: count(&early)},
			scheduler.Job{Name: "b", Every: 10 * time.Second, Run: count(&late)})
		want := func(a, b int32) {
			t.Helper()
			if early.Load() != a || late.Load() != b {
				t.Errorf("執行了 %d 和 %d 次，應為 %d 和 %d", early.Load(), late.Load(), a, b)
			}
		}
		want(1, 0)
		after(29 * time.Second)
		want(1, 2)
		wake <- struct{}{} // 管理員按了立即備份
		synctest.Wait()
		want(2, 2)
		after(time.Second)
		want(3, 3)
		stop()
		after(time.Hour)
		want(3, 3)
	})
}

// 一輪超過間隔時不會同時跑兩輪，錯過的也不會補做。
func TestSlowRoundIsNotOverlapped(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		var active, most, total atomic.Int32
		stop := run(t, nil, &bytes.Buffer{}, scheduler.Job{Name: "slow", Every: 10 * time.Second, AtStart: true, Run: func(context.Context) error {
			most.Store(max(most.Load(), active.Add(1)))
			defer active.Add(-1)
			total.Add(1)
			time.Sleep(25 * time.Second)
			return nil
		}})
		defer stop()
		after(26 * time.Second) // 第 10、20 秒的兩次都跳過
		if total.Load() != 1 {
			t.Errorf("第 26 秒執行了 %d 次", total.Load())
		}
		after(5 * time.Second)
		if total.Load() != 2 || most.Load() != 1 {
			t.Errorf("執行 %d 次，同時最多 %d", total.Load(), most.Load())
		}
	})
}

// 一項失敗、panic、逾時，或完全不理會取消，其他項都照常執行，自己下一輪也會再試。
func TestOneBadJobDoesNotStopOthers(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		var log bytes.Buffer
		var good, failing, panicking, slow atomic.Int32
		release := make(chan struct{})
		every := 10 * time.Second
		stop := run(t, nil, &log,
			scheduler.Job{Name: "fails", Every: every, Run: func(context.Context) error { failing.Add(1); return errors.New("壞掉了") }},
			scheduler.Job{Name: "panics", Every: every, Run: func(context.Context) error { panicking.Add(1); panic("炸掉了") }},
			scheduler.Job{Name: "slow", Every: every, Limit: 15 * time.Second, Run: func(ctx context.Context) error {
				slow.Add(1)
				<-ctx.Done()
				return ctx.Err()
			}},
			scheduler.Job{Name: "stuck", Every: every, Run: func(context.Context) error { <-release; return nil }},
			scheduler.Job{Name: "good", Every: every, Run: func(context.Context) error { good.Add(1); return nil }})
		after(61 * time.Second)
		if good.Load() != 6 || failing.Load() != 6 || panicking.Load() != 6 || slow.Load() != 3 {
			t.Errorf("正常 %d，失敗 %d，panic %d，逾時 %d", good.Load(), failing.Load(), panicking.Load(), slow.Load())
		}
		close(release)
		stop()
		for _, want := range []string{"自動工作失敗", "壞掉了", "自動工作異常中止", "炸掉了", "自動工作超過時間上限"} {
			if !strings.Contains(log.String(), want) {
				t.Errorf("紀錄裡沒有 %s", want)
			}
		}
	})
}

// 停止時立刻取消進行中的工作，並等它收尾。被中斷不算失敗。
func TestStopCancelsAndWaits(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		var log bytes.Buffer
		cleaned := false
		stop := run(t, nil, &log, scheduler.Job{Name: "backup", Every: time.Minute, AtStart: true, Run: func(ctx context.Context) error {
			<-ctx.Done()
			time.Sleep(15 * time.Second) // 結束子程序、清掉暫存檔
			cleaned = true
			return ctx.Err()
		}})
		stop()
		if !cleaned {
			t.Error("沒有等工作收尾")
		}
		if log.Len() != 0 {
			t.Errorf("正常停止不應留下紀錄：%s", &log)
		}
	})
}

// 還原資料庫期間不做，結束後照常。
func TestPausedDuringRestore(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		var restoring atomic.Bool
		var n atomic.Int32
		restoring.Store(true)
		ready := func() error {
			if restoring.Load() {
				return errors.New("還原中")
			}
			return nil
		}
		stop := run(t, ready, &bytes.Buffer{}, scheduler.Job{Name: "a", Every: time.Second, AtStart: true, Run: func(context.Context) error { n.Add(1); return nil }})
		defer stop()
		after(5*time.Second + time.Millisecond)
		if n.Load() != 0 {
			t.Errorf("還原中執行了 %d 次", n.Load())
		}
		restoring.Store(false)
		after(2 * time.Second)
		if n.Load() != 2 {
			t.Errorf("還原後執行了 %d 次", n.Load())
		}
	})
}
