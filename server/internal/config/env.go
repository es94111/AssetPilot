package config

import (
	"os"
	"sync"
)

// Env 是程式讀取環境變數的唯一入口。領域套件不直接呼叫 os.Getenv，
// 測試與雙站比對才能換成固定的值。
type Env struct {
	lookup func(string) (string, bool)
	file   *fileVars // 只有 Load 取得的 Env 才有
}

// fileVars 是從 ENV_PATH 補上的值，優先於環境變數。WriteEnvVars 會在執行中更新它，
// 對應 Node 直接改寫 process.env。
type fileVars struct {
	path   string
	mu     sync.RWMutex
	values map[string]string
}

func FromOS() Env { return Env{lookup: os.LookupEnv} }

// FromMap 給測試用，不會讀到執行環境的變數。
func FromMap(values map[string]string) Env {
	return Env{lookup: func(name string) (string, bool) { v, ok := values[name]; return v, ok }}
}

func (e Env) Lookup(name string) (string, bool) {
	if e.file != nil {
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
