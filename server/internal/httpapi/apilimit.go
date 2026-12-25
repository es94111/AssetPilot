package httpapi

import (
	"net/http"
	"strconv"
	"sync"
	"time"
)

// Rule 是一種額度：window 內最多 Limit 次。
type Rule struct {
	Limit  int
	Window time.Duration
}

// Decision 是一次限流的結果。
type Decision struct {
	Allowed   bool
	Limit     int
	Remaining int
	ResetAt   time.Time
	// RetryAfter 是被拒時建議等待的秒數，至少 1；放行時為 0。
	RetryAfter int
}

// Headers 對應 apiRateLimitHeaders。
func (d Decision) Headers() http.Header {
	h := http.Header{}
	h.Set("RateLimit-Limit", strconv.Itoa(d.Limit))
	h.Set("RateLimit-Remaining", strconv.Itoa(d.Remaining))
	if !d.Allowed {
		h.Set("Retry-After", strconv.Itoa(d.RetryAfter))
	}
	return h
}

const slidingMaxKeys = 5000

// SlidingLimiter 對應 SlidingWindowRateLimiter：記下時間窗內每次放行的時間。
// 被拒的請求不計入，時間到了就會恢復。
type SlidingLimiter struct {
	mu      sync.Mutex
	hits    map[string]*slidingHits
	rule    Rule
	maxKeys int
	serial  uint64
}

type slidingHits struct {
	at     []time.Time
	serial uint64 // 第一次出現的順序，容量滿時先移除最早的
}

func NewSlidingLimiter(rule Rule, maxKeys int) *SlidingLimiter {
	return &SlidingLimiter{hits: map[string]*slidingHits{}, rule: rule, maxKeys: maxKeys}
}

// Check 計入一次請求並回傳結果。
func (l *SlidingLimiter) Check(key string, now time.Time) Decision { return l.decide(key, now, true) }

// Peek 只看目前的額度，不計入。
func (l *SlidingLimiter) Peek(key string, now time.Time) Decision { return l.decide(key, now, false) }

func (l *SlidingLimiter) decide(key string, now time.Time, count bool) Decision {
	l.mu.Lock()
	defer l.mu.Unlock()
	entry := l.hits[key]
	if entry == nil {
		entry = &slidingHits{}
	}
	expired := 0
	for expired < len(entry.at) && !entry.at[expired].After(now.Add(-l.rule.Window)) {
		expired++
	}
	entry.at = entry.at[expired:]
	d := Decision{Limit: l.rule.Limit, ResetAt: now.Add(l.rule.Window)}
	if len(entry.at) >= l.rule.Limit {
		if len(entry.at) > 0 {
			d.ResetAt = entry.at[0].Add(l.rule.Window)
		}
		wait := d.ResetAt.Sub(now)
		d.RetryAfter = max(1, int((wait+time.Second-1)/time.Second))
		return d
	}
	if count {
		entry.at = append(entry.at, now)
		if entry.serial == 0 {
			l.serial++
			entry.serial = l.serial
			l.hits[key] = entry
			l.evict(now)
		}
	}
	if len(entry.at) > 0 {
		d.ResetAt = entry.at[0].Add(l.rule.Window)
	}
	d.Allowed, d.Remaining = true, l.rule.Limit-len(entry.at)
	return d
}

// evict 先清掉已過期的 key，仍超過上限就移除最早出現的。
func (l *SlidingLimiter) evict(now time.Time) {
	if len(l.hits) <= l.maxKeys {
		return
	}
	for k, e := range l.hits {
		if len(e.at) == 0 || !e.at[len(e.at)-1].After(now.Add(-l.rule.Window)) {
			delete(l.hits, k)
		}
	}
	for len(l.hits) > l.maxKeys {
		oldest, serial := "", uint64(0)
		for k, e := range l.hits {
			if serial == 0 || e.serial < serial {
				oldest, serial = k, e.serial
			}
		}
		delete(l.hits, oldest)
	}
}

// Keys 回傳目前記住幾個 key。
func (l *SlidingLimiter) Keys() int {
	l.mu.Lock()
	defer l.mu.Unlock()
	return len(l.hits)
}

// APIRules 是 /api/v1 的三種額度，對應 DEFAULT_API_RATE_LIMITS。
type APIRules struct{ TokenRead, TokenWrite, IP Rule }

func DefaultAPIRules() APIRules {
	const window = 5 * time.Minute
	return APIRules{TokenRead: Rule{600, window}, TokenWrite: Rule{120, window}, IP: Rule{1200, window}}
}

// APILimits 對應 lib/apiRateLimit.ts，整個程式共用一份。
type APILimits struct{ read, write, ip *SlidingLimiter }

func NewAPILimits(rules APIRules) *APILimits {
	return &APILimits{
		read:  NewSlidingLimiter(rules.TokenRead, slidingMaxKeys),
		write: NewSlidingLimiter(rules.TokenWrite, slidingMaxKeys),
		ip:    NewSlidingLimiter(rules.IP, slidingMaxKeys),
	}
}

// CheckIP 在驗證權杖之前呼叫，亂猜權杖也會消耗額度。
func (l *APILimits) CheckIP(ip string, now time.Time) Decision {
	if ip == "" {
		ip = "unknown"
	}
	return l.ip.Check(ip, now)
}

// CheckToken 在權杖通過驗證後呼叫。額度屬於權杖，不屬於使用者。
func (l *APILimits) CheckToken(tokenID, scope string, now time.Time) Decision {
	if IsWriteScope(scope) {
		return l.write.Check(tokenID, now)
	}
	return l.read.Check(tokenID, now)
}

// IsWriteScope 對應 isWriteScope，這些權限使用較嚴的寫入額度。
func IsWriteScope(scope string) bool {
	switch scope {
	case "transactions:write", "accounts:write", "categories:write", "invoices:write",
		"invoices:sync", "invoices:settings:write", "webhooks:manage",
		"planning:write", "activity:write", "recurring:write", "investments:write", "rates:write", "reconciliation:write", "batch:write", "attachments:write", "receipts:recognize":
		return true
	}
	return false
}
