package reconciliation

import (
	"testing"
	"time"
)

func TestMatchAmountBucketBounds(t *testing.T) {
	for _, c := range []struct {
		name              string
		ledger, statement float64
	}{
		{"adjacent-buckets", 10.019, 10.021},
		{"large-finite", 1e15, 1e15},
		{"finite-bucket-overflow", 1e308, 1e308},
	} {
		t.Run(c.name, func(t *testing.T) {
			for _, present := range []bool{false, true} {
				var ledger []LedgerEntry
				if present {
					ledger = []LedgerEntry{{ID: "entry", Date: "2026-01-01", Amount: c.ledger, Direction: "debit"}}
				}
				statement := []StatementEntry{{Line: 1, Date: "2026-01-02", Amount: c.statement, Direction: "debit"}}
				done := make(chan MatchResult, 1)
				go func() { done <- Match(ledger, statement, 3) }()
				select {
				case got := <-done:
					if present {
						if got.MatchedCount != 1 || len(got.Diffs) != 0 {
							t.Fatalf("amount match lost: %+v", got)
						}
					} else if got.MatchedCount != 0 || got.Counts.StatementOnly != 1 || len(got.Diffs) != 1 {
						t.Fatalf("unmatched statement lost: %+v", got)
					}
				case <-time.After(time.Second):
					t.Fatal("Match did not terminate within one second")
				}
			}
		})
	}
}
