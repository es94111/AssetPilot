package stockapi

import (
	"fmt"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 多一個一樣的定期定額會每個月多買一次，所以重送也要認得出來。
func TestPlanResent(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "u")
	testdb.User(t, s, "v")
	addStock(t, s, "u", "S1", "TW", 100)
	addStock(t, s, "v", "S2", "TW", 100)
	h := newSite(t, s, flat("100"))
	const ref = "0123456789abcdef0123456789abcdef"
	type reply struct {
		ID       string
		Inserted *bool
	}
	post := func(user, stock, extra string, amount int) reply {
		t.Helper()
		return testapi.Read[reply](t, h.Do(user, "POST", "/api/stock-recurring", fmt.Sprintf(`{"stockId":%q,"amount":%d,"frequency":"monthly","startDate":"2027-01-05"%s}`, stock, amount, extra)), 200)
	}
	with := `,"clientRef":"` + ref + `"`
	first, again, changed := post("u", "S1", with, 5000), post("u", "S1", with, 5000), post("u", "S1", with, 9000)
	if first.Inserted == nil || !*first.Inserted || again.Inserted == nil || *again.Inserted || again.ID != first.ID || changed.ID != first.ID || *changed.Inserted {
		t.Errorf("得到 %+v %+v %+v", first, again, changed)
	}
	if theirs := post("v", "S2", with, 5000); theirs.ID == first.ID || !*theirs.Inserted {
		t.Errorf("別人得到 %+v", theirs)
	}
	if plain := post("u", "S1", "", 5000); plain.Inserted != nil || plain.ID == first.ID {
		t.Errorf("沒有送 clientRef 時得到 %+v", plain)
	}
	if got := testdb.One[string](t, s, "SELECT string_agg(amount::int::text, ' ' ORDER BY user_id, created_at) FROM stock_recurring"); got != "5000 5000 5000" {
		t.Errorf("存了 %s", got)
	}
	if w := h.Do("u", "POST", "/api/stock-recurring", `{"stockId":"S1","amount":1,"frequency":"monthly","startDate":"2027-01-05","clientRef":"x"}`); w.Code != 400 || !strings.Contains(w.Body.String(), "clientRef") {
		t.Errorf("格式不對時得到 %d %s", w.Code, w.Body)
	}
}
