package httpapi

import (
	"sync"
	"time"
)

const maxEntries = 100_000

type entry struct {
	count   int
	resetAt time.Time
}

// Limiter 對應 lib/rateLimit.ts：固定時間窗，每個 key 各自計數。
type Limiter struct {
	mu     sync.Mutex
	hits   map[string]entry
	max    int
	window time.Duration
	now    func() time.Time
}

func NewLimiter(max int, window time.Duration) *Limiter {
	return &Limiter{hits: map[string]entry{}, max: max, window: window, now: time.Now}
}

func (l *Limiter) Allow(key string) bool {
	l.mu.Lock()
	defer l.mu.Unlock()
	now := l.now()
	if len(l.hits) >= maxEntries {
		for k, e := range l.hits {
			if now.After(e.resetAt) {
				delete(l.hits, k)
			}
		}
		if len(l.hits) >= maxEntries {
			clear(l.hits)
		}
	}
	e, ok := l.hits[key]
	if !ok || now.After(e.resetAt) {
		e = entry{resetAt: now.Add(l.window)}
	}
	e.count++
	l.hits[key] = e
	return e.count <= l.max
}
