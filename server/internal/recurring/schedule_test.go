package recurring_test

import (
	"os"
	"os/exec"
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
	cmd := exec.CommandContext(t.Context(), "node", "--experimental-transform-types", "--input-type=module", "-e",
		`import { getNextRecurringDate as next } from './lib/recurringSchedule.ts'; const start = '2026-01-31'; let d = start; const out = []; for (let i = 0; i < 4; i++) out.push(d = next(d, 'monthly', start)); console.log(out.join(' '))`)
	cmd.Dir, cmd.Env = "../../..", []string{"PATH=" + os.Getenv("PATH")}
	node, err := cmd.Output()
	if err != nil {
		t.Fatal(err)
	}
	if strings.Join(got, " ") != want || strings.TrimSpace(string(node)) != want {
		t.Errorf("1 月 31 日之後，Go 得到 %v，Node 得到 %s，應為 %s", got, node, want)
	}
}
