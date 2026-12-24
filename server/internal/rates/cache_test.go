package rates

import (
	"testing"

	"github.com/es94111/AssetPilot/server/internal/golden"
)

func TestInverseMatchesNode(t *testing.T) {
	for i, c := range golden.Load[struct {
		Rate       any
		Out, Error string
	}](t, "fx-inverse") {
		got, err := inverse(map[string]any{"conversion_rates": map[string]any{"USD": c.Rate}}, "USD")
		if c.Error != "" {
			if err == nil || err.Error() != c.Error {
				t.Errorf("第 %d 組 %v 得到 %v，應為錯誤 %s", i, c.Rate, err, c.Error)
			}
		} else if err != nil || got != c.Out {
			t.Errorf("第 %d 組 %v 得到 %q %v，應為 %q", i, c.Rate, got, err, c.Out)
		}
	}
	for _, bad := range []any{nil, "x", map[string]any{}, map[string]any{"conversion_rates": []any{}}} {
		if got, err := inverse(bad, "USD"); got != "" || err != nil {
			t.Errorf("%v 得到 %q %v", bad, got, err)
		}
	}
}
