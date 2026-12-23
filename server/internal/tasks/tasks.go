// Package tasks 管理回應送出後才做的工作，對應 Node 的 setImmediate 與沒有 await 的 Promise。
package tasks

import (
	"context"
	"fmt"
	"log/slog"
	"runtime/debug"
	"sync"
)

// Group 記住所有進行中的背景工作，關機時先等它們做完。
type Group struct {
	log    *slog.Logger
	ctx    context.Context
	cancel context.CancelFunc
	wg     sync.WaitGroup

	mu     sync.Mutex
	closed bool
}

func New(log *slog.Logger) *Group {
	ctx, cancel := context.WithCancel(context.Background())
	return &Group{log: log, ctx: ctx, cancel: cancel}
}

// Go 在背景執行 fn。錯誤與 panic 只寫進紀錄，不影響已送出的回應。
//
// fn 收到的 ctx 不會因為請求結束而取消，不要改用請求的 ctx。
// 關機開始後不再接受新工作，回傳 false。
func (g *Group) Go(name string, fn func(context.Context) error) bool {
	g.mu.Lock()
	defer g.mu.Unlock()
	if g.closed {
		g.log.Warn("關機中，略過背景工作", "task", name)
		return false
	}
	g.wg.Go(func() {
		defer func() {
			if p := recover(); p != nil {
				g.log.Error("背景工作異常中止", "task", name, "panic", fmt.Sprint(p), "stack", string(debug.Stack()))
			}
		}()
		if err := fn(g.ctx); err != nil {
			g.log.Error("背景工作失敗", "task", name, "err", err)
		}
	})
	return true
}

// Wait 等目前的工作做完，給測試確認結果用。
func (g *Group) Wait() { g.wg.Wait() }

// Close 不再接受新工作，並等進行中的做完。ctx 到期就取消它們，回傳錯誤。
func (g *Group) Close(ctx context.Context) error {
	g.mu.Lock()
	g.closed = true
	g.mu.Unlock()
	defer g.cancel()
	done := make(chan struct{})
	go func() {
		g.wg.Wait()
		close(done)
	}()
	select {
	case <-done:
		return nil
	case <-ctx.Done():
		return fmt.Errorf("背景工作沒有在期限內完成: %w", ctx.Err())
	}
}
