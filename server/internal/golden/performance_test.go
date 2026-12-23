package golden

import (
	"encoding/json/jsontext"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/stocks/performance"
)

func TestPerformance(t *testing.T) {
	rows := load[struct {
		Scenario string
		Input    performance.Input
		Out      jsontext.Value
	}](t, "performance")
	if len(rows) != 2012 {
		t.Fatalf("績效案例應為 2,012 筆，得到 %d", len(rows))
	}
	daily, trend := 0, 0
	for i, r := range rows {
		report, err := performance.Build(r.Input)
		if err != nil {
			t.Fatalf("第 %d 組 %s：%v", i, r.Scenario, err)
		}
		daily += len(report.Daily)
		trend += len(report.Trend)
		checkJSON(t, i, r.Scenario, report, r.Out)
	}
	if daily != 12391 || trend != 6156 {
		t.Fatalf("逐日估值 %d 筆，趨勢 %d 筆", daily, trend)
	}
}
