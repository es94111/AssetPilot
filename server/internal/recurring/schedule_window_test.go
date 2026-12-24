package recurring

import (
	"slices"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/golden"
)

func TestDatesInWindowMatchesNode(t *testing.T) {
	listed := 0
	for i, c := range golden.Load[struct {
		StartDate, Frequency, AfterDate, ThroughDate string
		LastGenerated                                *string
		MaxOccurrences                               int
		Out                                          []string
	}](t, "recurring-window") {
		w := Window{StartDate: c.StartDate, Frequency: c.Frequency, After: c.AfterDate, Through: c.ThroughDate, Max: c.MaxOccurrences}
		if c.LastGenerated != nil {
			w.LastGenerated = *c.LastGenerated
		}
		got := DatesInWindow(w)
		if got == nil || !slices.Equal(got, c.Out) {
			t.Fatalf("第 %d 筆 %+v：得到 %v，Node 是 %v", i, w, got, c.Out)
		}
		if len(got) > 0 {
			listed++
		}
	}
	if listed < 500 {
		t.Errorf("只有 %d 筆有入帳日，案例不夠", listed)
	}
}
