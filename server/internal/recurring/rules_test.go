package recurring_test

import (
	"cmp"
	"encoding/json"
	"fmt"
	"os"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/golden"
	"github.com/es94111/AssetPilot/server/internal/recurring"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// testdata/rules/recurring.json 的欄位說明在 Node 的 tests/lib/recurringRules.test.ts，兩邊用同一份。
func TestRecurringRules(t *testing.T) {
	type edit struct {
		Frequency string `json:"frequency"`
		Start     string `json:"start"`
		Today     string `json:"today"`
	}
	var cases []struct {
		Name      string   `json:"name"`
		Today     string   `json:"today"`
		Frequency string   `json:"frequency"`
		Start     string   `json:"start"`
		Last      string   `json:"last"`
		Paused    bool     `json:"paused"`
		Posted    []string `json:"posted"`
		Edit      *edit    `json:"edit"`
		Edits     []edit   `json:"edits"`
		Want      []string `json:"want"`
	}
	b, err := os.ReadFile("../../testdata/rules/recurring.json")
	if err == nil {
		err = json.Unmarshal(b, &cases)
	}
	if err != nil || len(cases) == 0 {
		t.Fatalf("讀不到共用案例：%v", err)
	}
	st := start(t, testdb.New(t), "")
	for i, c := range cases {
		u := fmt.Sprintf("r%02d", i)
		t.Run(c.Name, func(t *testing.T) {
			st.t = t
			today := cmp.Or(c.Today, "2026-12-23")
			post := func() {
				st.set(today + "T04:00:00Z")
				if w := st.send(u, "POST", api+"/process", ""); w.Code != 200 {
					t.Fatalf("%d %s", w.Code, w.Body)
				}
			}
			st.person(u, "Asia/Taipei")
			extra := ""
			if c.Last != "" {
				extra = "last_generated = '" + c.Last + "'"
			}
			st.rule(u, u, c.Frequency, c.Start, extra)
			for _, day := range c.Posted {
				st.exec(`INSERT INTO transactions (id, user_id, type, amount, date, source_recurring_id, scheduled_date, created_at)
					VALUES ($1 || $2, $1, 'expense', 70, $2, $1, $2, 0)`, u, day)
			}
			if c.Paused {
				st.exec("UPDATE recurring SET is_active = 0 WHERE id = $1", u)
				st.set(today + "T04:00:00Z")
				st.want(u, "PATCH", api+"/"+u+"/toggle", "", 200, `{"isActive":true}`)
			}
			post()
			if c.Edit != nil {
				c.Edits = append(c.Edits, *c.Edit)
			}
			for _, e := range c.Edits {
				st.want(u, "PUT", api+"/"+u, fmt.Sprintf(`{"frequency":%q,"startDate":%q,"amount":70,"note":"改過"}`,
					cmp.Or(e.Frequency, c.Frequency), e.Start), 200, `{"ok":true}`)
				today = cmp.Or(e.Today, today)
				post()
			}
			post() // 再執行一次也不會多
			st.wantDates(u, c.Want...)
		})
	}
}

func TestNextDateMatchesNode(t *testing.T) {
	for _, c := range golden.Load[struct {
		Last, Frequency, Start string
		Out                    string // Node 的 null 也讀成空字串
	}](t, "recurring-next-anchored") {
		if got := recurring.NextDate(c.Last, c.Frequency, c.Start); got != c.Out {
			t.Errorf("%q %s（起始日 %q）的下一期是 %q，應為 %q", c.Last, c.Frequency, c.Start, got, c.Out)
		}
	}
}
