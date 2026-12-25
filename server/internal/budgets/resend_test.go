package budgets_test

import (
	"net/http"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const refA, refB = "0123456789abcdef0123456789abcdef", "fedcba9876543210fedcba9876543210"

var refCases = []struct {
	table, path, first, changed string
	created                     int
}{
	{"budgets", "/api/budgets", `"amount":5,"yearMonth":"2026-11"}`, `"amount":6,"yearMonth":"2026-11"}`, 200},
	{"savings_goals", "/api/goals", `"name":"旅行","targetAmount":5,"targetDate":"2027-01-01"}`, `"name":"京都","targetAmount":6,"targetDate":"2027-01-01"}`, 201},
}

// 沒收到回應再送一次：回傳第一次存好的那一筆，不會多一筆，也不會偷偷改掉內容。
func TestCreateWithRef(t *testing.T) {
	s, a := setup(t)
	for _, c := range refCases {
		send := func(user, ref, body, want string) {
			t.Helper()
			w := a.Do(user, "POST", c.path, `{`+ref+body)
			if w.Code != c.created || strings.Contains(w.Body.String(), `"inserted"`) != (want != "") || !strings.Contains(w.Body.String(), want) {
				t.Errorf("%s 得到 %d %s，應包含 %s", c.path, w.Code, w.Body, want)
			}
		}
		count := func(want int) {
			t.Helper()
			if n := testdb.One[int](t, s, "SELECT count(*) FROM "+c.table); n != want {
				t.Errorf("%s 有 %d 筆，應為 %d", c.table, n, want)
			}
		}
		snapshot := func() string {
			return testdb.One[string](t, s, "SELECT string_agg(x::text, '' ORDER BY id) FROM "+c.table+" x")
		}
		send("u", `"clientRef":"`+refA+`",`, c.first, `"inserted":true`)
		saved := snapshot()
		send("u", `"clientRef":"`+refA+`",`, c.first, `"inserted":false`)
		send("u", `"clientRef":"`+refA+`",`, c.changed, `"inserted":false`)
		if got := snapshot(); got != saved {
			t.Errorf("重送改到內容：%s，原本 %s", got, saved)
		}
		send("other", `"clientRef":"`+refA+`",`, c.first, `"inserted":true`) // 別人用同一個識別碼，是別人自己的
		count(2)
		a.Want("u", "POST", c.path, `{"clientRef":"abc",`+c.first, 400, bad("clientRef", "clientRef 須為 32 個小寫十六進位字元"))
		testdb.Exec(t, s, "DELETE FROM "+c.table)
		send("u", `"clientRef":"`+refA+`",`, c.first, `"inserted":true`) // 已經刪掉的，再送就是重新新增
		testdb.Exec(t, s, "DELETE FROM "+c.table)
		send("u", "", c.first, "")
		count(1)
	}
	a.Want("u", "POST", "/api/budgets", `{"clientRef":"`+refB+`",`+refCases[0].changed, 409, conflict) // 不同的識別碼照常擋下同月份同分類
}

// 同一個識別碼同時送出 20 次，每次都成功，但只多一筆。
func TestCreateSameRefTogether(t *testing.T) {
	for _, c := range refCases {
		t.Run(c.table, func(t *testing.T) {
			lockCases(t, func(t *testing.T, s *store.Store, a *testapi.API, locked bool) {
				responses := send(t, s, a, c.table, func(int) *http.Request { return a.Request("u", "POST", c.path, `{"clientRef":"`+refA+`",`+c.first) })
				got, inserted := testdb.Statuses(responses), 0
				for _, w := range responses {
					if strings.Contains(w.Body.String(), `"inserted":true`) {
						inserted++
					}
				}
				if n := testdb.One[int](t, s, "SELECT count(*) FROM "+c.table); n != 1 || inserted != 1 {
					t.Errorf("上鎖=%v 時有 %d 筆、%d 次說是新增，應該都是 1", locked, n, inserted)
				}
				if locked != (got[c.created] == testdb.Workers) { // 沒有鎖時由主鍵擋下，其餘的會失敗
					t.Errorf("上鎖=%v 時回應 %v", locked, got)
				}
			})
		})
	}
}
