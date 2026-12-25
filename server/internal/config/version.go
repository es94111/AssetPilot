package config

import (
	"encoding/json/v2"
	"os"
)

// AppVersion 是 AssetPilot 的版號，取自執行目錄的 changelog.json，映像內是 /app/changelog.json。讀不到時是空字串。
func AppVersion() string {
	var v struct {
		Current string `json:"currentVersion"`
	}
	if b, err := os.ReadFile("changelog.json"); err != nil || json.Unmarshal(b, &v) != nil {
		return ""
	}
	return v.Current
}
