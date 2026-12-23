package core

import (
	"reflect"
	"sync"
)

// Shared 回傳整個程式共用的一份 T，第一次用到時才由 build 建立。
//
// 好幾個群組要共用同一份狀態時用這個，例如報價快取、匯入進度、API Token 的額度。
// 提供的套件自己包成一個函式，其他套件呼叫它，不必修改 Deps：
//
//	func From(d *core.Deps) *Service { return core.Shared(d, New) }
func Shared[T any](d *Deps, build func(*Deps) *T) *T {
	v, _ := d.shared.LoadOrStore(reflect.TypeFor[T](), &sharedValue[T]{})
	s := v.(*sharedValue[T])
	s.once.Do(func() { s.value = build(d) })
	return s.value
}

type sharedValue[T any] struct {
	once  sync.Once
	value *T
}
