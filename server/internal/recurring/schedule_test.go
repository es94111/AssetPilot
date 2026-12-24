package recurring_test

import (
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/recurring"
)

// 每月 31 日的固定收支過了 2 月之後要回到月底，和定期定額相同。
func TestMonthEndIsKept(t *testing.T) {
	const want = "2026-02-28 2026-03-31 2026-04-30 2026-05-31"
	const start = "2026-01-31"
	var got []string
	for day := start; len(got) < 4; {
		day = recurring.NextDate(day, "monthly", start)
		got = append(got, day)
	}
	if strings.Join(got, " ") != want {
		t.Errorf("1 月 31 日之後得到 %v，應為 %s", got, want)
	}
}
