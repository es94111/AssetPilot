package imports

import (
	"sync/atomic"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func TestImportState(t *testing.T) {
	now := time.UnixMilli(1_800_000_000_000)
	d := &core.Deps{Now: func() time.Time { return now }}
	s := StateFrom(d)
	if s != StateFrom(d) {
		t.Fatal("同一個程式必須共用一份")
	}
	if _, ok := s.Progress("u1"); ok || s.Busy("u1") {
		t.Fatal("還沒匯入就有進度")
	}

	run, ok := s.Begin("u1", 10)
	if !ok || !s.Busy("u1") {
		t.Fatal("第一個匯入應該拿到鎖")
	}
	if _, ok := s.Begin("u1", 5); ok {
		t.Fatal("同一位使用者不能同時匯入兩份")
	}
	other, ok := s.Begin("u2", 1)
	if !ok {
		t.Fatal("不同使用者不該互相影響")
	}
	other.Close()

	run.Update(4, PhaseWriting)
	if p, ok := s.Progress("u1"); !ok || p != (Progress{Processed: 4, Total: 10, Phase: PhaseWriting, StartedAt: now.UnixMilli()}) {
		t.Fatalf("進行中的進度不符：%+v", p)
	}
	now = now.Add(time.Minute) // 進行中的匯入沒有期限
	if p, ok := s.Progress("u1"); !ok || p.CompletedAt != nil {
		t.Fatalf("進行中的進度不該過期：%+v", p)
	}
	run.Finish(10, 10, PhaseFinalizing)
	if !s.Busy("u1") {
		t.Fatal("鎖要等 Close 才放開")
	}
	run.Close()
	run.Close()
	if p, ok := s.Progress("u1"); !ok || p.Processed != 10 || p.CompletedAt == nil || *p.CompletedAt != now.UnixMilli() {
		t.Fatalf("完成的進度不符：%+v", p)
	}

	// 5 秒內再匯入一次，前一次的到期不能影響新的進度。
	next, ok := s.Begin("u1", 3)
	if !ok {
		t.Fatal("結束後應該可以再匯入")
	}
	run.Close()
	now = now.Add(6 * time.Second)
	if p, ok := s.Progress("u1"); !ok || p.Total != 3 || p.CompletedAt != nil {
		t.Fatalf("新的匯入進度被前一次影響：%+v", p)
	}
	next.Update(2, PhaseWriting)
	next.Close() // 沒有結果就離開
	if p, ok := s.Progress("u1"); !ok || p.Processed != 0 || p.Total != 3 || p.Phase != PhaseFinalizing || p.CompletedAt == nil || p.StartedAt != now.UnixMilli() {
		t.Fatalf("中途離開要記為失敗：%+v", p)
	}
	now = now.Add(5*time.Second + time.Millisecond)
	if _, ok := s.Progress("u1"); ok || s.Busy("u1") {
		t.Fatal("結果應在 5 秒後消失")
	}
}

func TestImportStateConcurrent(t *testing.T) {
	s := StateFrom(&core.Deps{Now: time.Now})
	var held, runs atomic.Int32
	testdb.Together(testdb.Workers, func(int) {
		for range 200 {
			run, ok := s.Begin("u1", 1)
			s.Progress("u1")
			if !ok {
				continue
			}
			if held.Add(1) != 1 {
				t.Error("同時有兩個匯入拿到鎖")
			}
			run.Update(1, PhaseWriting)
			runs.Add(1)
			held.Add(-1)
			run.Close()
		}
	})
	if runs.Load() == 0 || s.Busy("u1") {
		t.Fatalf("成功 %d 次，鎖是否還在：%v", runs.Load(), s.Busy("u1"))
	}
}
