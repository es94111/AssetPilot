package httpapi

import (
	"sync"
	"time"
)

// TTLMap 是有期限、有容量上限的記憶體暫存，給 OAuth state、Passkey 挑戰碼、
// App 登入票券使用，對應 lib/memoryStorePrune.ts 與各處自己寫的清掃。
//
// 只在存取時清掃，不建立計時器，閒置時程式才不會一直被喚醒。
type TTLMap[K comparable, V any] struct {
	mu      sync.Mutex
	items   map[K]ttlItem[V]
	ttl     time.Duration
	maxKeys int
	now     func() time.Time
}

type ttlItem[V any] struct {
	value V
	at    time.Time
}

func NewTTLMap[K comparable, V any](ttl time.Duration, maxKeys int, now func() time.Time) *TTLMap[K, V] {
	return &TTLMap[K, V]{items: map[K]ttlItem[V]{}, ttl: ttl, maxKeys: max(1, maxKeys), now: now}
}

// prune 與 Node 相同，剛好到期仍有效，超過才刪除。
func (m *TTLMap[K, V]) prune(now time.Time) {
	for k, item := range m.items {
		if now.Sub(item.at) > m.ttl {
			delete(m.items, k)
		}
	}
}

// Set 存入新值並重新計時。滿了會先移除最舊的一筆，避免大量請求用光記憶體。
func (m *TTLMap[K, V]) Set(key K, value V) {
	m.mu.Lock()
	defer m.mu.Unlock()
	now := m.now()
	m.prune(now)
	if _, exists := m.items[key]; !exists && len(m.items) >= m.maxKeys {
		var oldest K
		var oldestAt time.Time
		found := false
		for k, item := range m.items {
			if !found || item.at.Before(oldestAt) {
				oldest, oldestAt, found = k, item.at, true
			}
		}
		delete(m.items, oldest)
	}
	m.items[key] = ttlItem[V]{value, now}
}

// Get 讀取但不刪除。
func (m *TTLMap[K, V]) Get(key K) (V, bool) { return m.read(key, false) }

// Take 取出並刪除。只能用一次的憑證一律用這個，同時送出的請求只有一個會拿到。
func (m *TTLMap[K, V]) Take(key K) (V, bool) { return m.read(key, true) }

func (m *TTLMap[K, V]) read(key K, remove bool) (V, bool) {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.prune(m.now())
	item, ok := m.items[key]
	if ok && remove {
		delete(m.items, key)
	}
	return item.value, ok
}

// Len 清掉過期的資料後回傳剩下的筆數。
func (m *TTLMap[K, V]) Len() int {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.prune(m.now())
	return len(m.items)
}
