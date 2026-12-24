package appauth

import (
	"slices"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/golden"
)

// 對應 tests/lib/playIntegrity.test.ts，另外窮舉各欄位缺少或不符的組合。
func TestEvaluateMatchesNode(t *testing.T) {
	passed := 0
	for i, c := range golden.Load[struct {
		Env      string   `json:"env"`
		Expected string   `json:"expected"`
		Verdict  *verdict `json:"verdict"`
		Reasons  []string `json:"reasons"`
	}](t, "integrity-verdict") {
		env := config.FromMap(map[string]string{"PLAY_INTEGRITY_PACKAGE_NAME": c.Env})
		if got := evaluate(c.Verdict, packageName(env), c.Expected, false); !slices.Equal(got, c.Reasons) {
			t.Fatalf("第 %d 筆 %+v 得到 %q", i, c, got)
		}
		if len(c.Reasons) == 0 {
			passed++
		}
	}
	if passed == 0 {
		t.Error("案例沒有涵蓋通過的情況")
	}
}
