package tasks

import (
	"bytes"
	"context"
	"errors"
	"log/slog"
	"strings"
	"sync/atomic"
	"testing"
	"time"
)

func TestGroupLogsFailures(t *testing.T) {
	var out bytes.Buffer
	g := New(slog.New(slog.NewTextHandler(&out, nil)))
	var ran atomic.Int32
	g.Go("fails", func(context.Context) error { ran.Add(1); return errors.New("boom") })
	g.Go("panics", func(context.Context) error { ran.Add(1); panic("oops") })
	g.Wait()
	if ran.Load() != 2 {
		t.Fatalf("執行 %d 項，應為 2 項", ran.Load())
	}
	for _, want := range []string{"task=fails", "boom", "task=panics", "oops"} {
		if !strings.Contains(out.String(), want) {
			t.Errorf("紀錄缺少 %q", want)
		}
	}
}

func TestCloseWaitsThenRefuses(t *testing.T) {
	g := New(slog.New(slog.DiscardHandler))
	release, done := make(chan struct{}), make(chan error, 1)
	var finished atomic.Bool
	g.Go("slow", func(context.Context) error { <-release; finished.Store(true); return nil })
	go func() { done <- g.Close(t.Context()) }()
	for g.Go("probe", func(context.Context) error { return nil }) {
		time.Sleep(time.Millisecond) // 等 Close 開始
	}
	close(release)
	if err := <-done; err != nil || !finished.Load() {
		t.Fatalf("Close 應等工作做完，err=%v finished=%v", err, finished.Load())
	}
}

func TestCloseCancelsAfterDeadline(t *testing.T) {
	g := New(slog.New(slog.DiscardHandler))
	stopped := make(chan struct{})
	g.Go("stuck", func(ctx context.Context) error { <-ctx.Done(); close(stopped); return nil })
	ctx, cancel := context.WithTimeout(t.Context(), 20*time.Millisecond)
	defer cancel()
	if err := g.Close(ctx); !errors.Is(err, context.DeadlineExceeded) {
		t.Fatalf("應回報逾時，得到 %v", err)
	}
	<-stopped
}
