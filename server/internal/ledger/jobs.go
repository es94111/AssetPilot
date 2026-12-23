package ledger

import (
	"context"
	"errors"
	"fmt"
	"runtime/debug"
	"sync"
	"time"

	"github.com/es94111/AssetPilot/server/internal/store"
)

// jobTimeout 是一次固定收支最久的執行時間，避免卡住時後面的請求一直等。
const jobTimeout = time.Minute

// guarded 把 panic 轉成錯誤，自動工作出錯時不影響使用者原本的請求。
func guarded(fn func() error) (err error) {
	defer func() {
		if p := recover(); p != nil {
			err = fmt.Errorf("自動工作異常中止: %v\n%s", p, debug.Stack())
		}
	}()
	return fn()
}

// checks 記住每個擁有者上次檢查時的狀態，狀態沒變就不用再跑。呼叫端負責上鎖。
type checks map[string]string

// maxChecks 避免清單隨使用者人數無限長大。清空只會讓下一次請求多檢查一次，
// 不會重複產生交易。
const maxChecks = 10_000

func (c checks) set(owner, state string) {
	if _, ok := c[owner]; !ok && len(c) >= maxChecks {
		clear(c)
	}
	c[owner] = state
}

// once 讓同一個擁有者的工作排隊執行，而且狀態沒變就不重跑。
//
// Node 是單執行緒，後到的請求本來就會等前一個做完，才讀得到剛產生的交易。
type once struct {
	mu   sync.Mutex
	done checks
	busy map[string]chan struct{}
	// later 是等不到鎖的擁有者，以及什麼時候再試。同一個畫面會同時送出好幾個請求，不能每個都等一次。
	later map[string]time.Time
}

const retryAfter = 2 * time.Second

func newOnce() *once {
	return &once{done: checks{}, busy: map[string]chan struct{}{}, later: map[string]time.Time{}}
}

// run 先用 state 取得目前狀態，和上次成功時不同才執行 work。
func (o *once) run(ctx context.Context, owner string, state func(context.Context) (string, error), work func(context.Context) error) error {
	if err := o.enter(ctx, owner); err != nil {
		return err
	}
	defer o.leave(owner)
	if o.postponed(owner) {
		return nil
	}
	ctx, cancel := detach(ctx, jobTimeout)
	defer cancel()
	current, err := state(ctx)
	if err != nil {
		return err
	}
	o.mu.Lock()
	unchanged := o.done[owner] == current
	o.mu.Unlock()
	if unchanged {
		return nil
	}
	err = guarded(func() error { return work(ctx) })
	o.mu.Lock()
	defer o.mu.Unlock()
	if err != nil {
		delete(o.done, owner)
		if errors.Is(err, store.ErrBusy) {
			o.later[owner] = time.Now().Add(retryAfter)
		}
		return err
	}
	o.done.set(owner, current)
	return nil
}

func (o *once) postponed(owner string) bool {
	o.mu.Lock()
	defer o.mu.Unlock()
	at, ok := o.later[owner]
	if ok && time.Now().After(at) {
		delete(o.later, owner)
		return false
	}
	return ok
}

func (o *once) enter(ctx context.Context, owner string) error {
	for {
		o.mu.Lock()
		running, ok := o.busy[owner]
		if !ok {
			o.busy[owner] = make(chan struct{})
			o.mu.Unlock()
			return nil
		}
		o.mu.Unlock()
		select {
		case <-running:
		case <-ctx.Done():
			return ctx.Err()
		}
	}
}

func (o *once) leave(owner string) {
	o.mu.Lock()
	defer o.mu.Unlock()
	close(o.busy[owner])
	delete(o.busy, owner)
}
