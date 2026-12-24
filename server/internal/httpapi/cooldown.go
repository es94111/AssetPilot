package httpapi

import (
	"sync"
	"time"
)

// Cooldown 對應 lib/ttlCooldown.ts：同一個 key 在冷卻時間內只放行一次。
//
// 只用來減少重複查詢。是否重複執行要靠資料庫判斷，程式重啟後紀錄就不見了。
type Cooldown struct {
	mu      sync.Mutex
	last    map[string]time.Time
	ttl     time.Duration
	maxKeys int
}

func NewCooldown(ttl time.Duration, maxKeys int) *Cooldown {
	return &Cooldown{last: map[string]time.Time{}, ttl: max(time.Millisecond, ttl), maxKeys: max(1, maxKeys)}
}

func (c *Cooldown) prune(now time.Time) {
	for k, at := range c.last {
		if now.Sub(at) >= c.ttl {
			delete(c.last, k)
		}
	}
}

// TryAcquire 不在冷卻中就記下時間並回傳 true。滿了會先移除最舊的 key。
func (c *Cooldown) TryAcquire(key string, now time.Time) bool {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.prune(now)
	if _, cooling := c.last[key]; cooling {
		return false
	}
	if len(c.last) >= c.maxKeys {
		oldest, oldestAt, found := "", time.Time{}, false
		for k, at := range c.last {
			if !found || at.Before(oldestAt) {
				oldest, oldestAt, found = k, at, true
			}
		}
		delete(c.last, oldest)
	}
	c.last[key] = now
	return true
}

// Size 清掉過期的紀錄後回傳剩下的筆數。
func (c *Cooldown) Size(now time.Time) int {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.prune(now)
	return len(c.last)
}

func (c *Cooldown) Clear() {
	c.mu.Lock()
	defer c.mu.Unlock()
	clear(c.last)
}
