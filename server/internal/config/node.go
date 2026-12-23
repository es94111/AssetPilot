package config

import "github.com/es94111/AssetPilot/server/internal/textx"

// NodeBehind 回答後面是不是還有 Node（Next.js）。過渡期 Go 放在它前面，用 LEGACY_URL 轉送還沒搬過來的請求。
//
// 有 Node 時，資料表的建立與升級由 Node 負責；沒有時由 Go 負責。
func NodeBehind(env Env) bool { return textx.Trim(env.Get("LEGACY_URL")) != "" }
