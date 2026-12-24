package config

import (
	"maps"
	"os"
	"slices"
	"strings"
	"sync"
	"time"
)

// Env 是程式讀取環境變數的唯一入口。領域套件不直接呼叫 os.Getenv，
// 測試與雙站比對才能換成固定的值。
type Env struct {
	lookup func(string) (string, bool)
	names  func() []string
	file   *fileVars         // 只有 Load 取得的 Env 才有
	fixed  map[string]string // With 指定的值
}

// fileVars 是從 ENV_PATH 補上的值，優先於環境變數。WriteEnvVars 會在執行中更新它，
// 對應 Node 直接改寫 process.env。
type fileVars struct {
	path   string
	mu     sync.RWMutex
	values map[string]string

	seen     map[string]string // 上次讀到的檔案內容，用來找出後來改過的設定
	modified time.Time
	size     int64
}

// runtimeKeys 是可以從後台修改、立即生效的設定。過渡期 Node 也會改寫檔案，所以每次使用前
// 都看檔案有沒有變。其他設定和 Node 一樣，重新啟動才生效。
var runtimeKeys = map[string]bool{
	"MEGA_S4_BUCKET": true, "MEGA_S4_REGION": true, "MEGA_S4_ENDPOINT": true, "MEGA_S4_PREFIX": true,
	"MEGA_S4_ACCESS_KEY_ID": true, "MEGA_S4_SECRET_ACCESS_KEY": true,
	"VAPID_PUBLIC_KEY": true, "VAPID_PRIVATE_KEY": true,
}

func (f *fileVars) refresh() {
	info, err := os.Stat(f.path)
	if err != nil {
		return
	}
	f.mu.Lock()
	defer f.mu.Unlock()
	if info.ModTime().Equal(f.modified) && info.Size() == f.size {
		return
	}
	content, err := readEnvFile(f.path)
	if err != nil {
		return
	}
	current := parseEnvFile(content)
	for key := range runtimeKeys {
		if value, ok := current[key]; ok && value != f.seen[key] {
			f.values[key] = value
		}
	}
	f.seen, f.modified, f.size = current, info.ModTime(), info.Size()
}

// With 回傳指定了幾個值的 Env，優先於環境變數與檔案，不會寫回檔案。
func (e Env) With(values map[string]string) Env {
	fixed := maps.Clone(values)
	for name, value := range e.fixed {
		if _, ok := fixed[name]; !ok {
			fixed[name] = value
		}
	}
	e.fixed = fixed
	return e
}

func FromOS() Env {
	return Env{lookup: os.LookupEnv, names: func() []string {
		var names []string
		for _, entry := range os.Environ() {
			name, _, _ := strings.Cut(entry, "=")
			names = append(names, name)
		}
		return names
	}}
}

// FromMap 給測試用，不會讀到執行環境的變數。
func FromMap(values map[string]string) Env {
	return Env{
		lookup: func(name string) (string, bool) { v, ok := values[name]; return v, ok },
		names:  func() []string { return slices.Collect(maps.Keys(values)) },
	}
}

// Names 對應 Object.keys(process.env)，依名稱排序。只有要整批保存設定的備份才需要，
// 其他地方直接用 Get。
func (e Env) Names() []string {
	var names []string
	if e.names != nil {
		names = e.names()
	}
	if e.file != nil {
		e.file.mu.RLock()
		names = slices.AppendSeq(names, maps.Keys(e.file.values))
		e.file.mu.RUnlock()
	}
	slices.Sort(names)
	return slices.Compact(names)
}

func (e Env) Lookup(name string) (string, bool) {
	if v, ok := e.fixed[name]; ok {
		return v, true
	}
	if e.file != nil {
		if runtimeKeys[name] {
			e.file.refresh()
		}
		e.file.mu.RLock()
		v, ok := e.file.values[name]
		e.file.mu.RUnlock()
		if ok {
			return v, true
		}
	}
	if e.lookup == nil {
		return "", false
	}
	return e.lookup(name)
}

// Get 對應 process.env.NAME || ""。
func (e Env) Get(name string) string {
	v, _ := e.Lookup(name)
	return v
}

// Production 對應 process.env.NODE_ENV === "production"。next start 會自動設定這個值，
// 所以沒有設定時視為正式環境，Cookie 才不會漏掉 Secure。
func (e Env) Production() bool {
	v := e.Get("NODE_ENV")
	return v == "" || v == "production"
}
