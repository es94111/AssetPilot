package userdata

import (
	"errors"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/httpapi"
)

// 大檔案可以傳比較久，小檔案和其他端點一樣只有 5 分鐘。
func TestUploadTime(t *testing.T) {
	q := newTurns(nil)
	for size, want := range map[int64]time.Duration{0: 5 * time.Minute, 30: 5 * time.Minute, 50 << 20: 5 * time.Minute, 100 << 20: 10 * time.Minute, maxBundle: 20 * time.Minute, maxBundle * 2: 20 * time.Minute, -1: 20 * time.Minute} {
		if got := q.uploadTime(size); got != want {
			t.Errorf("%d 位元組可以傳 %v，應為 %v", size, got, want)
		}
	}
}

func TestTurns(t *testing.T) {
	q := newTurns(nil)
	q.wait = 20 * time.Millisecond
	done, err := q.take(t.Context(), "a")
	if err != nil {
		t.Fatal(err)
	}
	if other, err := q.take(t.Context(), "b"); err != nil {
		t.Error("不同的人不必互相等待", err)
	} else {
		other()
	}
	var reject *httpapi.RejectError
	if _, err := q.take(t.Context(), "a"); !errors.As(err, &reject) || reject.Response.Status != 429 {
		t.Errorf("等太久應回 429，得到 %v", err)
	}
	q.wait = time.Minute
	next := make(chan error, 1)
	go func() {
		done, err := q.take(t.Context(), "a")
		if err == nil {
			done()
		}
		next <- err
	}()
	done()
	if err := <-next; err != nil {
		t.Error("前一個做完後應該輪到下一個", err)
	}
	if len(q.busy) != 0 {
		t.Errorf("做完後仍留下 %d 個", len(q.busy))
	}
}
