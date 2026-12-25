package dividends

import (
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const ref = "0123456789abcdef0123456789abcdef"

func sendRef(t testing.TB, h *testapi.API, user, body string, inserted bool) createdBody {
	t.Helper()
	got := testapi.Read[createdBody](t, h.Do(user, "POST", api, strings.TrimSuffix(body, "}")+`,"clientRef":"`+ref+`"}`), 201)
	if got.Inserted == nil || *got.Inserted != inserted {
		t.Errorf("inserted 應為 %v，得到 %+v", inserted, got)
	}
	return got
}

// 同一個 clientRef 重送時只有一筆股利，連帶的合成買進也不會變兩份。
func TestCreateResent(t *testing.T) {
	s, h := ledger(t)
	first := sendRef(t, h, "u", full, true)
	again := sendRef(t, h, "u", full, false)
	if again.ID != first.ID || value(again.StockBuyID) != value(first.StockBuyID) || value(again.DripBuyID) != value(first.DripBuyID) || value(first.StockBuyID) == "" || value(first.DripBuyID) == "" {
		t.Errorf("重送得到 %+v，第一次是 %+v", again, first)
	}
	sendRef(t, h, "u", `{"stockId":"tw","date":"2026-02-02","cashDividend":7,"accountId":"sec"}`, false)
	if got := rows(t, s); got != "1 2" {
		t.Errorf("共 %s", got)
	}
	// 別人的帳本有自己的一筆，沒有合成買進時是 null。
	theirs := sendRef(t, h, "other", `{"stockId":"foreign","date":"2026-01-05","cashDividend":7,"accountId":"theirs"}`, true)
	if theirs.ID == first.ID || theirs.StockBuyID != nil || theirs.DripBuyID != nil {
		t.Errorf("別人得到 %+v", theirs)
	}
	if again := sendRef(t, h, "other", `{"stockId":"foreign","date":"2026-01-05","cashDividend":7,"accountId":"theirs"}`, false); again.ID != theirs.ID || again.StockBuyID != nil {
		t.Errorf("別人重送得到 %+v", again)
	}
	if w := h.Do("u", "POST", api, strings.TrimSuffix(full, "}")+`,"clientRef":"x"}`); w.Code != 400 || !strings.Contains(w.Body.String(), "clientRef") {
		t.Errorf("格式不對時得到 %d %s", w.Code, w.Body)
	}
}

func TestCreateResentTogether(t *testing.T) {
	s, h := ledger(t)
	testdb.Together(testdb.Workers, func(int) {
		testapi.Read[createdBody](t, h.Do("u", "POST", api, strings.TrimSuffix(full, "}")+`,"clientRef":"`+ref+`"}`), 201)
	})
	if got := rows(t, s); got != "1 2" {
		t.Errorf("共 %s", got)
	}
}
