package push

import (
	"context"
	"sync"
	"time"

	"github.com/es94111/AssetPilot/server/internal/dbq"
)

// 金鑰和資料庫登記的不同時，有瀏覽器推播的人先留給金鑰相符的執行個體，它才能一起送到瀏覽器與手機。
// 只有一個執行個體時不會有人來送，所以等過 patience 還沒有人登記，就自己送到手機。

const (
	patience   = 15 * time.Minute // 三次掃描，金鑰相符的執行個體早就該送了
	forgetWait = 24 * time.Hour   // 事件通常過了當天就不再出現，留著沒有用
	maxWaits   = 10_000
)

type wait struct {
	userID string
	event  Event
}

// waits 記住這個執行個體什麼時候第一次看到還沒有人送的事件。重新啟動就重新等。
type waits struct {
	mu    sync.Mutex
	since map[wait]time.Time
}

// over 回答是不是等夠久了，第一次看到時開始計時。滿了就先不記新的，等舊的離開，才不會有人一直重新等。
func (w *waits) over(k wait, now time.Time) bool {
	w.mu.Lock()
	defer w.mu.Unlock()
	if at, ok := w.since[k]; ok && now.Sub(at) < forgetWait {
		return now.Sub(at) >= patience
	}
	for old, at := range w.since {
		if now.Sub(at) >= forgetWait {
			delete(w.since, old)
		}
	}
	if w.since == nil {
		w.since = map[wait]time.Time{}
	}
	if len(w.since) < maxWaits {
		w.since[k] = now
	}
	return false
}

func (w *waits) drop(k wait) {
	w.mu.Lock()
	defer w.mu.Unlock()
	delete(w.since, k)
}

// abandoned 回答這則是不是等夠久了還沒有人送。
func (s *Service) abandoned(ctx context.Context, userID string, event Event, now time.Time) (bool, error) {
	claimed, err := dbq.New(s.d.Store.Pool).PushClaimed(ctx, dbq.PushClaimedParams{UserID: userID, Category: event.Category, EventKey: event.Key})
	if err != nil {
		return false, err
	}
	k := wait{userID, event}
	if claimed {
		s.waits.drop(k)
		return false, nil
	}
	return s.waits.over(k, now), nil
}
