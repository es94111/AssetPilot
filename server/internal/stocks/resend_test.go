package stocks

import (
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const refA, refB = "0123456789abcdef0123456789abcdef", "fedcba9876543210fedcba9876543210"

type sent struct {
	ID       string
	Inserted *bool
}

func withRef(ref string) string { return `,"clientRef":"` + ref + `"` }

// 沒有收到回應的買賣用同一個 clientRef 重送時，不會變成兩筆。
func TestCreateResent(t *testing.T) {
	s := testdb.New(t)
	h := ledgerWith(t, s)
	post := func(user, content string, inserted bool) string {
		t.Helper()
		got := testapi.Read[sent](t, h.Do(user, "POST", trades, content), 201)
		if got.ID == "" || got.Inserted == nil || *got.Inserted != inserted {
			t.Fatalf("%s 得到 %+v，inserted 應為 %v", content, got, inserted)
		}
		return got.ID
	}
	count := func() int { return testdb.One[int](t, s, "SELECT count(*)::int FROM stock_transactions") }

	buy := post("u", body("tw", "buy", day, 1000, withRef(refA)), true)
	// 賣光以後再送一次同樣的賣出，不能說股數不夠。
	sale := body("tw", "sell", day, 1000, withRef(refB))
	sell := post("u", sale, true)
	expect(t, send(t, h, "POST", trades, body("tw", "sell", day, 1000, "")), 400, "賣出股數不可超過 2026-01-05 當下持有 (0 股)")
	if again := post("u", sale, false); again != sell {
		t.Errorf("重送得到 %s，應為 %s", again, sell)
	}
	// 內容改過也回傳第一次的，由畫面決定要不要修改那一筆。
	if again := post("u", body("tw", "buy", "2026-02-02", 5, withRef(refA)), false); again != buy {
		t.Errorf("內容不同時得到 %s，應為 %s", again, buy)
	}
	if got := testdb.One[string](t, s, "SELECT date || ' ' || trim_scale(shares) FROM stock_transactions WHERE id = $1", buy); got != day+" 1000" || count() != 2 {
		t.Errorf("第一次的內容變成 %s，共 %d 筆", got, count())
	}
	// 別人用了相同的 clientRef，各自記一筆，也看不出對方有沒有。
	if theirs := post("other", body("foreign", "buy", day, 1, withRef(refA)), true); theirs == buy || count() != 3 {
		t.Errorf("別人的識別碼 %s，共 %d 筆", theirs, count())
	}
	// 被拒絕時什麼都沒有寫入，修正後可以用同一個再送。
	other := strings.Repeat("ab", 16)
	expect(t, send(t, h, "POST", trades, body("tw", "sell", day, 1, withRef(other))), 400, "賣出股數不可超過 2026-01-05 當下持有 (0 股)")
	post("u", body("tw", "buy", day, 1, withRef(other)), true)

	// 存好後又刪掉的，再送一次會重新新增。
	if w := send(t, h, "DELETE", trades+"/"+sell, ""); w.Code != 200 {
		t.Fatalf("刪除得到 %d %s", w.Code, w.Body)
	}
	if again := post("u", sale, true); again != sell {
		t.Errorf("刪掉後重送得到 %s", again)
	}

	for _, ref := range []string{`"abc"`, `"` + strings.ToUpper(refA) + `"`, `"` + refA + ` "`, `5`, `true`, `{}`} {
		expect(t, send(t, h, "POST", trades, body("tw", "buy", day, 1, `,"clientRef":`+ref)), 400, "clientRef 須為 32 個小寫十六進位字元")
	}
	for _, extra := range []string{"", `,"clientRef":null`, `,"clientRef":""`} { // 沒有送時和以前相同
		if w := send(t, h, "POST", trades, body("tw", "buy", day, 1, extra)); w.Code != 201 || strings.Contains(w.Body.String(), "inserted") {
			t.Errorf("%q 得到 %d %s", extra, w.Code, w.Body)
		}
	}
	if count() != 7 {
		t.Errorf("共 %d 筆", count())
	}
}

func TestCreateResentTogether(t *testing.T) {
	s := testdb.New(t)
	h := ledgerWith(t, s)
	got := make([]sent, testdb.Workers)
	testdb.Together(testdb.Workers, func(i int) {
		got[i] = testapi.Read[sent](t, h.Do("u", "POST", trades, body("tw", "buy", day, 1, withRef(refA))), 201)
	})
	first := 0
	for _, g := range got {
		if g.ID != got[0].ID || g.Inserted == nil {
			t.Errorf("得到 %+v", g)
		} else if *g.Inserted {
			first++
		}
	}
	if n := testdb.One[int](t, s, "SELECT count(*)::int FROM stock_transactions"); n != 1 || first != 1 {
		t.Errorf("存了 %d 筆，%d 個說是自己新增的", n, first)
	}
}
