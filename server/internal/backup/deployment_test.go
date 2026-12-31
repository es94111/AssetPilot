package backup

import (
	"os"
	"regexp"
	"slices"
	"strings"
	"testing"
)

// .env.example 列的設定都要存進備份，災難復原以後網站才會和原本一樣。新增設定時漏掉的話，這裡會失敗。
func TestSettingsAreBackedUp(t *testing.T) {
	example, err := os.ReadFile("../../../.env.example")
	if err != nil {
		t.Fatal(err)
	}
	// 備份庫與 OpenBao 自己的憑證、只用一次的搬移金鑰、給反向代理的檔案位置與錯誤回報，本來就不存。
	left := []string{"OPENBAO_TOKEN", "ASSETPILOT_MIGRATION_KEY", "SSL_CERT", "SSL_KEY"}
	names := regexp.MustCompile(`(?m)^#? ?([A-Z][A-Z0-9_]+)=`).FindAllStringSubmatch(string(example), -1)
	for _, m := range names {
		name := m[1]
		want := !slices.Contains(left, name) && !strings.HasPrefix(name, "ASSETPILOT_RESTIC_") && !strings.HasPrefix(name, "SENTRY_")
		if got := deployable(name, false); got != want {
			t.Errorf("%s 存進備份=%v，應為 %v", name, got, want)
		}
	}
	if len(names) < 80 {
		t.Errorf("只讀到 %d 個設定", len(names))
	}
}
