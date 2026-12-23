// Package golden 讀取 Node 產生的標準答案。其他套件的測試用 Load，這裡的測試集中核對各套件的純計算。
package golden

import (
	"encoding/json/v2"
	"os"
	"testing"
)

// Load 讀取 testdata/golden/<name>.json，只能在 server/internal 下一層的套件使用。
// 檔案不存在或是空的時測試失敗，不會略過。
func Load[T any](t testing.TB, name string) []T {
	t.Helper()
	b, err := os.ReadFile("../../testdata/golden/" + name + ".json")
	if err != nil {
		t.Fatalf("讀不到標準答案，請先準備 Node 參考版本並執行 testdata/gen.mjs，見 server/README.md: %v", err)
	}
	var v []T
	if err := json.Unmarshal(b, &v, json.MatchCaseInsensitiveNames(true)); err != nil {
		t.Fatal(err)
	}
	if len(v) == 0 {
		t.Fatalf("%s 是空的，不能當成通過", name)
	}
	t.Logf("%s：%d 筆", name, len(v))
	return v
}
