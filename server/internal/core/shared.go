package core

import (
	"fmt"
	"reflect"
	"runtime"
	"strings"
	"sync"
)

// Shared 回傳整個程式共用的一份 T，第一次用到時才由 build 建立。
//
// 好幾個群組要共用同一份狀態時用這個，例如報價快取、匯入進度、API Token 的額度。
// 提供的套件自己包成一個函式，其他套件呼叫它，不必修改 Deps：
//
//	func From(d *core.Deps) *Service { return core.Shared(d, New) }
//
// T 必須是呼叫的套件自己宣告的型別，否則直接 panic。型別就是鍵，兩個套件剛好都用
// httpapi.TTLMap[string, string] 時會拿到同一份，登入和授權的一次性憑證就混在一起了。
func Shared[T any](d *Deps, build func(*Deps) *T) *T {
	t := reflect.TypeFor[T]()
	if caller := callerPackage(); t.PkgPath() != caller {
		panic(fmt.Sprintf("core.Shared：%v 不是 %s 自己宣告的型別", t, caller))
	}
	v, _ := d.shared.LoadOrStore(t, sync.OnceValue(func() *T { return build(d) }))
	return v.(func() *T)()
}

// callerPackage 回傳呼叫 Shared 的套件路徑。
func callerPackage() string {
	var pc [1]uintptr
	runtime.Callers(3, pc[:]) // 略過 Callers、callerPackage 與 Shared
	frame, _ := runtime.CallersFrames(pc[:]).Next()
	slash := strings.LastIndexByte(frame.Function, '/') + 1
	name, _, _ := strings.Cut(frame.Function[slash:], ".")
	return frame.Function[:slash] + name
}
