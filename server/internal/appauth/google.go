package appauth

import (
	"encoding/json"
	"strings"
	"sync"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/jsin"
)

type serviceAccount struct {
	Email string `json:"client_email"`
	Key   string `json:"private_key"`
}

// googleClient 用服務帳號呼叫 Play Integrity API。
type googleClient struct {
	once   sync.Once
	parsed *serviceAccount
}

// account 對應 getServiceAccount，只在第一次使用時解析，沒有設定或格式不對時回傳 nil。
func (g *googleClient) account(d *core.Deps) *serviceAccount {
	g.once.Do(func() {
		raw := d.Env.Get("PLAY_INTEGRITY_SERVICE_ACCOUNT_JSON")
		if jsin.Trim(raw) == "" {
			return
		}
		var sa serviceAccount
		// 解析錯誤的訊息可能帶有內容，所以只寫固定文字。
		if json.Unmarshal([]byte(raw), &sa) != nil {
			d.Log.Warn("PLAY_INTEGRITY_SERVICE_ACCOUNT_JSON 不是正確的 JSON，略過完整性檢查")
			return
		}
		if sa.Email == "" || sa.Key == "" {
			d.Log.Warn("PLAY_INTEGRITY_SERVICE_ACCOUNT_JSON 缺少 client_email 或 private_key，略過完整性檢查")
			return
		}
		// 從 .env 讀入時，換行常寫成 \n 兩個字元。
		sa.Key = strings.ReplaceAll(sa.Key, `\n`, "\n")
		g.parsed = &sa
	})
	return g.parsed
}
