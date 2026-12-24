package reconciliation

import (
	"encoding/json/v2"
	"fmt"
	"reflect"
	"slices"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/golden"
)

func TestMatchGolden(t *testing.T) {
	scenarios := map[string]bool{}
	var total Counts
	for i, c := range golden.Load[struct {
		Scenario   string
		Ledger     []LedgerEntry
		Statement  []StatementEntry
		WindowDays float64
		Out        MatchResult
	}](t, "reconciliation-match") {
		got := Match(c.Ledger, c.Statement, c.WindowDays)
		if !reflect.DeepEqual(got, c.Out) {
			t.Fatalf("第 %d 筆 %s 不同\nGo   %s\nNode %s", i, c.Scenario, show(got), show(c.Out))
		}
		slices.Reverse(c.Ledger)
		slices.Reverse(c.Statement)
		if again := Match(c.Ledger, c.Statement, c.WindowDays); !reflect.DeepEqual(got, again) {
			t.Fatalf("第 %d 筆 %s 換了輸入順序就不同", i, c.Scenario)
		}
		scenarios[c.Scenario] = true
		total.LedgerOnly += got.Counts.LedgerOnly
		total.StatementOnly += got.Counts.StatementOnly
		total.AmountMismatch += got.Counts.AmountMismatch
	}
	if len(scenarios) < 25 || total.LedgerOnly == 0 || total.StatementOnly == 0 || total.AmountMismatch == 0 {
		t.Errorf("案例不夠完整：%d 種，%+v", len(scenarios), total)
	}
}

func show(v any) string { b, _ := json.Marshal(v); return string(b) }

// 兩萬筆對兩萬筆，分布在一整年，金額都不相同。
func TestMatchLargest(t *testing.T) {
	const n = 20000
	ledger, statement := make([]LedgerEntry, n), make([]StatementEntry, n)
	for i := range n {
		date := time.Date(2026, 1, 1+i%365, 0, 0, 0, 0, time.UTC).Format(time.DateOnly)
		ledger[i] = LedgerEntry{ID: fmt.Sprintf("%05d", i), Date: date, Amount: float64(i), Direction: "debit"}
		statement[i] = StatementEntry{Line: i, Date: date, Amount: float64(i) + 0.5, Direction: "debit"}
	}
	start := time.Now()
	got := Match(ledger, statement, 3)
	t.Logf("用了 %s", time.Since(start))
	if got.Counts != (Counts{AmountMismatch: n}) || got.MatchedCount != 0 {
		t.Errorf("結果不符：%+v", got.Counts)
	}
}
