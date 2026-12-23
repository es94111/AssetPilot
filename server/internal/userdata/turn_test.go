package userdata

import (
	"errors"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/httpapi"
)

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
