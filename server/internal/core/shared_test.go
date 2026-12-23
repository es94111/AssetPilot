package core

import (
	"sync"
	"sync/atomic"
	"testing"
)

type counter struct{ d *Deps }

func TestSharedBuildsOnce(t *testing.T) {
	d, other := &Deps{}, &Deps{}
	var built atomic.Int64
	build := func(d *Deps) *counter { built.Add(1); return &counter{d} }
	got := make([]*counter, 20)
	var wg sync.WaitGroup
	for i := range got {
		wg.Go(func() { got[i] = Shared(d, build) })
	}
	wg.Wait()
	for _, c := range got {
		if c != got[0] || c.d != d {
			t.Fatal("同一份 Deps 應拿到同一個元件")
		}
	}
	if built.Load() != 1 {
		t.Errorf("建立了 %d 次", built.Load())
	}
	if Shared(other, build) == got[0] {
		t.Error("不同的 Deps 不能共用，測試之間才不會互相影響")
	}
}
