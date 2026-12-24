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

func panicOf(f func()) (value any) {
	defer func() { value = recover() }()
	f()
	return nil
}

// 用別人的型別當鍵，會默默拿到其他套件的資料。
func TestSharedRejectsForeignTypes(t *testing.T) {
	d := &Deps{}
	if panicOf(func() { Shared(d, func(*Deps) *map[string]string { return nil }) }) == nil {
		t.Error("沒有名稱的型別應該 panic")
	}
	if panicOf(func() { Shared(d, func(*Deps) *sync.Map { return nil }) }) == nil {
		t.Error("其他套件的型別應該 panic")
	}
}

func TestSharedRepeatsBuildPanic(t *testing.T) {
	d := &Deps{}
	for range 2 {
		if got := panicOf(func() { Shared(d, func(*Deps) *counter { panic("建立失敗") }) }); got != "建立失敗" {
			t.Errorf("每次都要回報建立失敗，不能默默回傳 nil，得到 %v", got)
		}
	}
}
