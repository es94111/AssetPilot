package calendar

import (
	"encoding/json/jsontext"
	"encoding/json/v2"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/golden"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

func TestRangeMatchesNode(t *testing.T) {
	for i, c := range golden.Load[struct {
		Anchor, Zone, Today string
		View                usertime.CalendarView
		At                  time.Time
		Range               *usertime.CalendarRange
	}](t, "calendar-range") {
		got, ok := usertime.RangeFor(c.Anchor, c.View)
		if ok != (c.Range != nil) || ok && got != *c.Range {
			t.Errorf("第 %d 組 %s %s 得到 %v %v，應為 %v", i, c.Anchor, c.View, got, ok, c.Range)
		}
		if today, err := usertime.Today(c.At, zone(c.Zone)); err != nil || today != c.Today {
			t.Errorf("第 %d 組 %s %s 得到 %s %v，應為 %s", i, c.Zone, c.At, today, err, c.Today)
		}
	}
}

// same 比對 JSON 內容，不比欄位順序，陣列順序要相同。
func same(t *testing.T, i int, got any, want jsontext.Value) {
	t.Helper()
	b, err := json.Marshal(got)
	if err != nil {
		t.Fatal(err)
	}
	value := jsontext.Value(b)
	if err := value.Canonicalize(); err != nil {
		t.Fatal(err)
	}
	if err := want.Canonicalize(); err != nil {
		t.Fatal(err)
	}
	if string(value) != string(want) {
		t.Errorf("第 %d 組得到 %s\n應為 %s", i, value, want)
	}
}

func TestEventsMatchNode(t *testing.T) {
	kinds := map[string]int{}
	for i, c := range golden.Load[struct {
		Range              usertime.CalendarRange
		Transactions       []dbq.CalendarTransactionsRow
		Dividends          []dbq.CalendarDividendsRow
		RecurringSchedules []dbq.CalendarSchedulesRow
		Totals             []dbq.CalendarDailyTotalsRow
		Events, Daily      jsontext.Value
	}](t, "calendar-events") {
		events := build(c.Range, c.Transactions, c.Dividends, c.RecurringSchedules)
		for _, e := range events {
			kinds[e.Kind]++
		}
		same(t, i, events, c.Events)
		same(t, i, sumDays(c.Range, c.Totals), c.Daily)
	}
	for _, kind := range []string{"transaction", "dividend", "recurring"} {
		if kinds[kind] < 1000 {
			t.Errorf("%s 只有 %d 個", kind, kinds[kind])
		}
	}
}

func TestInvalidRange(t *testing.T) {
	r := usertime.CalendarRange{From: "2026-10-12", To: "2026-10-06"}
	if n := len(sumDays(r, []dbq.CalendarDailyTotalsRow{{Date: "2026-10-08", Type: "income", Total: 100}})); n != 0 {
		t.Errorf("無效的區間得到 %d 天", n)
	}
	if events := build(r, []dbq.CalendarTransactionsRow{{ID: "a", Date: "2026-10-08"}}, nil, nil); events == nil || len(events) != 0 {
		t.Errorf("無效的區間得到 %v", events)
	}
}
