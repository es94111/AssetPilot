package userdata

import (
	"context"
	"io"
	"net/http"
	"os"
	"sync"
	"time"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
)

// turnWait 是排隊的期限。一般的備份幾秒就還原完，等得到；前面是很大的備份時請使用者稍後再試，
// 不讓瀏覽器一直停著，也不讓等待中的暫存檔越積越多。
const turnWait = 30 * time.Second

// turns 讓備份與還原排隊，由整個程式共用。
//
// 同一個人一次只能有一個，所以暫存檔最多是「正在操作的人數」份。還原另外全站一次只做一份：
// 它會佔用資料庫連線好幾分鐘，也是唯一會把整張照片放進記憶體的批次工作。
type turns struct {
	mu   sync.Mutex
	busy map[string]chan struct{} // 只有進行中的才在裡面，做完就移除
	wait time.Duration
}

func newTurns(*core.Deps) *turns { return &turns{busy: map[string]chan struct{}{}, wait: turnWait} }

const everyone = "" // 全站的那一個

// take 取得 key 的順位，等太久時回 429。用完要呼叫 done。
func (t *turns) take(ctx context.Context, key string) (done func(), err error) {
	timer := time.NewTimer(t.wait)
	defer timer.Stop()
	for {
		t.mu.Lock()
		other := t.busy[key]
		if other == nil {
			mine := make(chan struct{})
			t.busy[key] = mine
			t.mu.Unlock()
			return func() {
				t.mu.Lock()
				delete(t.busy, key)
				t.mu.Unlock()
				close(mine)
			}, nil
		}
		t.mu.Unlock()
		select {
		case <-other:
		case <-timer.C:
			return nil, httpapi.Reject(http.StatusTooManyRequests, "另一份備份正在處理，請稍後再試")
		case <-ctx.Done():
			return nil, ctx.Err()
		}
	}
}

// tempFile 建立暫存檔，並立刻移除名稱，所以成功、失敗或程式中途結束都不會留下來。用完要關閉。
func tempFile() (*os.File, error) {
	f, err := os.CreateTemp("", "assetpilot-bundle-*")
	if err != nil {
		return nil, err
	}
	if err := os.Remove(f.Name()); err != nil {
		_ = f.Close()
		return nil, err
	}
	return f, nil
}

// upload 把請求內容寫到暫存檔，回傳大小。備份最多 200 MiB，不放進記憶體。
func upload(body io.Reader) (f *os.File, size int64, err error) {
	if f, err = tempFile(); err != nil {
		return nil, 0, err
	}
	if size, err = io.Copy(f, io.LimitReader(body, maxBundle+1)); err != nil {
		_ = f.Close()
		return nil, 0, err
	}
	return f, size, nil
}
