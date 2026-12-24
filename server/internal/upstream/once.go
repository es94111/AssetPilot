package upstream

import (
	"context"
	"errors"
	"sync"
	"time"

	"github.com/es94111/AssetPilot/server/internal/httpapi"
)

// Once 讓同一個 key 同時只執行一次，其他人等它做完並拿到同一個結果，
// 對應 Node 各處的 inFlight Map。零值可以直接使用。
type Once[V any] struct {
	mu    sync.Mutex
	calls map[string]*call[V]
}

type call[V any] struct {
	done  chan struct{}
	value V
	err   error
}

// Do 執行 fn，或等待正在執行的同一個 key。
//
// fn 收到的 ctx 不會因為第一個請求離開而取消，因為其他人可能還在等，所以 fn 要自己設期限。
// 等待的人離開時立刻回傳，不影響正在執行的工作。
func (o *Once[V]) Do(ctx context.Context, key string, fn func(context.Context) (V, error)) (V, error) {
	o.mu.Lock()
	if c := o.calls[key]; c != nil {
		o.mu.Unlock()
		select {
		case <-c.done:
			return c.value, c.err
		case <-ctx.Done():
			var zero V
			return zero, ctx.Err()
		}
	}
	c := &call[V]{done: make(chan struct{}), err: errors.New("抓取資料時異常中止")} // fn 發生 panic 時等待的人會拿到這個錯誤
	if o.calls == nil {
		o.calls = map[string]*call[V]{}
	}
	o.calls[key] = c
	o.mu.Unlock()
	defer func() {
		o.mu.Lock()
		delete(o.calls, key)
		o.mu.Unlock()
		close(c.done)
	}()
	c.value, c.err = fn(context.WithoutCancel(ctx))
	return c.value, c.err
}

// Cache 是有筆數上限的限時快取，同一個 key 同時只抓一次。
// 每筆可以有自己的期限，剛好到期就算過期，和 Node 相同。
type Cache[V any] struct {
	items *httpapi.TTLMap[string, expiring[V]]
	calls Once[V]
	now   func() time.Time
}

type expiring[V any] struct {
	value V
	until time.Time
}

// NewCache 的 longest 是最長的期限，只用來清掉過期的資料。
func NewCache[V any](longest time.Duration, maxKeys int, now func() time.Time) *Cache[V] {
	return &Cache[V]{items: httpapi.NewTTLMap[string, expiring[V]](longest, maxKeys, now), now: now}
}

func (c *Cache[V]) get(key string) (V, bool) {
	item, ok := c.items.Get(key)
	if !ok || !c.now().Before(item.until) {
		var zero V
		return zero, false
	}
	return item.value, true
}

// Load 先讀快取，沒有才執行 fetch。fetch 回傳失效的時間，零值代表這次的結果不要快取。
// fetch 收到的 ctx 不會因為請求結束而取消，要自己設期限，見 Once.Do。
func (c *Cache[V]) Load(ctx context.Context, key string, fetch func(context.Context) (V, time.Time, error)) (V, error) {
	if v, ok := c.get(key); ok {
		return v, nil
	}
	return c.calls.Do(ctx, key, func(ctx context.Context) (V, error) {
		// 前一次抓取可能剛好在讀快取之後完成，再看一次才不會重複抓。
		if v, ok := c.get(key); ok {
			return v, nil
		}
		v, until, err := fetch(ctx)
		if err == nil && !until.IsZero() {
			c.items.Set(key, expiring[V]{v, until})
		}
		return v, err
	})
}
