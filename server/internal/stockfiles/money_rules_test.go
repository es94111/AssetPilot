package stockfiles

import (
	"encoding/json"
	"fmt"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/golden"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

type importResult struct{ trades, response string }

// importEach 讓每個案例由不同的使用者匯入，Go 與 Node 各用一個內容相同的資料庫。
// 確認兩邊的回應與寫入的交易都相同，再回傳結果。Node 只啟動一次。
func importEach(t *testing.T, cases ...[]any) []importResult {
	t.Helper()
	goDB, nodeDB := testdb.New(t), testdb.New(t)
	var requests []nodeRequest
	for i, rows := range cases {
		user := fmt.Sprint("u", i)
		seed(t, goDB, user)
		seed(t, nodeDB, user)
		requests = append(requests, nodeRequest{user, "POST", tradesPath + "/import", rowsBody(t, rows...)})
	}
	h, node := newAPI(t, goDB), runNode(t, nodeDB, requests)
	out := make([]importResult, len(cases))
	for i, q := range requests {
		list := func(s *store.Store) string {
			return testdb.One[string](t, s, `SELECT COALESCE(string_agg(concat_ws(' ', date, type, trim_scale(shares), trim_scale(price), '手續費', trim_scale(fee), '稅', trim_scale(tax)), ', '
				ORDER BY date, type, fee), '沒有') FROM stock_transactions WHERE user_id = $1`, q.User)
		}
		w := h.Do(q.User, q.Method, q.Path, q.Body)
		out[i] = importResult{list(goDB), strings.TrimSpace(w.Body.String())}
		if other := list(nodeDB); w.Code != node[i].Status || out[i].trades != other || !sameJSON(t, w.Body.Bytes(), node[i].Body) {
			t.Errorf("第 %d 個案例兩邊不同\nGo   %d %s\n%s\nNode %d %s\n%s", i, w.Code, out[i].response, out[i].trades, node[i].Status, node[i].Body, other)
		}
	}
	return out
}

func sameJSON(t *testing.T, a, b []byte) bool {
	t.Helper()
	var x, y any
	if err := json.Unmarshal(a, &x); err != nil {
		t.Fatal(err)
	}
	if err := json.Unmarshal(b, &y); err != nil {
		t.Fatal(err)
	}
	left, _ := json.Marshal(x)
	right, _ := json.Marshal(y)
	return string(left) == string(right)
}

func TestTradeTypesMatchNode(t *testing.T) {
	for i, c := range golden.Load[struct {
		In  any
		Out *string
	}](t, "import-trade-types") {
		want := ""
		if c.Out != nil {
			want = *c.Out
		}
		if got := tradeType(c.In); got != want {
			t.Errorf("第 %d 筆 %v 得到 %q，應為 %q", i, c.In, got, want)
		}
	}
}

// 類型看不懂時要列入錯誤，不能當成賣出。
func TestUnknownTypeIsNotSell(t *testing.T) {
	kinds := [][2]string{{"Buy", "buy"}, {"買入", "buy"}, {"現股買進", "buy"}, {" SELL ", "sell"}, {"現股賣出", "sell"}, {"股利", ""}, {"融資買進", ""}, {"沖賣", ""}}
	var cases [][]any
	for _, kind := range kinds {
		cases = append(cases, []any{object{"date": "2026-05-04", "type": kind[0], "symbol": "2330", "shares": 1000, "price": 500, "fee": 0, "tax": 0}})
	}
	for i, got := range importEach(t, cases...) {
		kind, want := kinds[i][0], kinds[i][1]
		if want == "" {
			if got.trades != "沒有" || !strings.Contains(got.response, "未知類型「"+kind+"」") {
				t.Errorf("類型「%s」應列入錯誤：%+v", kind, got)
			}
		} else if !strings.Contains(got.trades, " "+want+" ") {
			t.Errorf("類型「%s」應是 %s：%+v", kind, want, got)
		}
	}
}

// 手續費留白時和手動新增一樣自動計算，明確填 0 才是 0。
func TestBlankFeeIsCalculated(t *testing.T) {
	fees := []struct {
		in   any
		want string
	}{{nil, "712"}, {"", "712"}, {" ", "712"}, {"0", "0"}, {0, "0"}, {"35", "35"}}
	var cases [][]any
	for _, fee := range fees {
		cases = append(cases, []any{object{"date": "2026-05-04", "type": "buy", "symbol": "2330", "shares": 1000, "price": 500, "fee": fee.in}})
	}
	us := object{"date": "2026-05-04", "type": "buy", "symbol": "AAPL", "market": "US", "shares": 10, "price": 200}
	got := importEach(t, append(cases, []any{us})...)
	for i, fee := range fees {
		if !strings.HasSuffix(got[i].trades, "手續費 "+fee.want+" 稅 0") {
			t.Errorf("手續費填 %#v 應是 %s：%+v", fee.in, fee.want, got[i])
		}
	}
	if last := got[len(got)-1]; !strings.HasSuffix(last.trades, "手續費 0 稅 0") {
		t.Errorf("美股不自動計算手續費：%+v", last)
	}
}
