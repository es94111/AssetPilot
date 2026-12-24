package dividends

import (
	"encoding/json"
	"fmt"
	"os"
	"reflect"
	"slices"
	"strconv"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/stocks"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// ruleCase 是 testdata/rules/dividend-sync.json 的一個案例，Node 的 tests/lib/stockDividendSync.test.ts 也用同一份。
type ruleCase struct {
	Name     string                 `json:"name"`
	Market   string                 `json:"market"` // 沒填是 TW
	Trades   [][]any                `json:"trades"` // 日期、股數，負數是賣出。第三欄是配股產生的買進：「配股」有系統備註，「已連結」連到第一筆股利、備註被改過
	Recorded [][4]any               `json:"recorded"`
	Events   [][3]any               `json:"events"`  // 日期、息或權、每股金額
	Details  map[string]*[2]float64 `json:"details"` // 沒有的日期代表查不到
	Want     []string               `json:"want"`    // 新增的「日期 現金 配股」
	Skipped  int                    `json:"skipped"`
	Errors   []string               `json:"errors"`
	Notes    []string               `json:"notes"` // 新增的備註，沒填就不檢查
}

func ruleCases(t *testing.T) (out []ruleCase) {
	t.Helper()
	b, err := os.ReadFile("../../testdata/rules/dividend-sync.json")
	if err == nil {
		err = json.Unmarshal(b, &out)
	}
	if err != nil || len(out) == 0 {
		t.Fatalf("讀不到共用案例：%v", err)
	}
	for i := range out {
		if out[i].Market == "" {
			out[i].Market = stocks.TW
		}
	}
	return out
}

func TestSyncRules(t *testing.T) {
	for _, c := range ruleCases(t) {
		t.Run(c.Name, func(t *testing.T) {
			h := &holding{stockID: "s", market: c.Market, symbol: "2330"}
			var trades []stocks.TradeShares
			for _, v := range c.Trades {
				trade := stocks.TradeShares{Date: v[0].(string), Type: "buy", Shares: v[1].(float64), Price: 5}
				if len(v) > 2 {
					trade.Price, trade.Note = 0, StockNotePrefix
					if v[2] == "已連結" {
						trade.Note, trade.DividendID = "贈股", "0"
					}
				}
				if trade.Shares < 0 {
					trade.Type, trade.Shares = "sell", -trade.Shares
				}
				trades = append(trades, trade)
			}
			held := &holdings{byKey: map[string]*holding{stocks.MarketKey(c.Market, "2330"): h}, recorded: map[string][]record{}}
			var given []stocks.DividendShares
			for i, v := range c.Recorded {
				given = append(given, stocks.DividendShares{ID: strconv.Itoa(i), Date: v[0].(string), Shares: v[2].(float64)})
				held.recorded["s"] = append(held.recorded["s"], record{v[0].(string), v[3].(string), v[1].(float64), v[2].(float64)})
			}
			var err error
			if h.trades, err = withGifts(trades, given); err != nil {
				t.Fatal(err)
			}
			var events []event
			for _, v := range c.Events {
				events = append(events, event{market: c.Market, symbol: "2330", date: v[0].(string), kind: v[1].(string), perShare: v[2].(float64)})
			}
			got, notes := []string{}, []string{}
			out, err := held.plan(events, func(e event) (*detail, error) {
				if d := c.Details[e.date]; d != nil {
					return &detail{d[0], d[1]}, nil
				}
				return nil, nil
			}, func(r Record) error {
				got = append(got, r.Date+" "+jsin.Text(r.Cash)+" "+jsin.Text(r.StockShares))
				notes = append(notes, r.Note)
				return nil
			})
			if err != nil || !slices.Equal(got, c.Want) || out.Skipped != c.Skipped || !slices.Equal(out.Errors, c.Errors) {
				t.Errorf("得到 %q，略過 %d，錯誤 %q，%v\n應為 %q，略過 %d，錯誤 %q", got, out.Skipped, out.Errors, err, c.Want, c.Skipped, c.Errors)
			}
			if c.Notes != nil && !slices.Equal(notes, c.Notes) {
				t.Errorf("備註是 %q，應為 %q", notes, c.Notes)
			}
		})
	}
}

// 所有共用案例放進同一個帳號，每個案例一檔股票，Go 與 Node 各從 API 同步一次。
func TestSyncRulesMatchNode(t *testing.T) {
	cases := ruleCases(t)
	goDB, nodeDB := testdb.New(t), testdb.New(t)
	replies := map[string]any{}
	var list [][]any
	want := map[string][]string{}
	for i, c := range cases {
		id := fmt.Sprintf("r%03d", i)
		symbol := strings.ToUpper(id)
		paid := map[string]float64{}
		for _, v := range c.Events {
			date := v[0].(string)
			if c.Market == stocks.US {
				paid[date] = v[2].(float64)
				continue
			}
			var y, m, d int
			_, _ = fmt.Sscanf(date, "%d-%d-%d", &y, &m, &d)
			list = append(list, exRight(fmt.Sprintf("%d年%02d月%02d日", y-1911, m, d), symbol, jsin.Text(v[2]), v[1].(string)))
			if detail := c.Details[date]; detail != nil {
				replies[twseDetail+"response=json&STK_NO="+symbol+"&T1="+strings.ReplaceAll(date, "-", "")] = detailOf(jsin.Text(detail[0]), jsin.Text(detail[1]))
			}
		}
		if c.Market == stocks.US {
			replies["chart/"+symbol] = yahooDividends(paid)
		}
		for _, v := range c.Recorded {
			want[id] = append(want[id], fmt.Sprint(v[0], " ", jsin.Text(v[1]), " ", jsin.Text(v[2])))
		}
		want[id] = append(want[id], c.Want...)
		slices.Sort(want[id])
	}
	replies[twseList] = listOf(list...)
	for _, s := range []*store.Store{goDB, nodeDB} {
		testdb.User(t, s, "u")
		for i, c := range cases {
			id := fmt.Sprintf("r%03d", i)
			testdb.Exec(t, s, `INSERT INTO stocks (id, user_id, symbol, name, market) VALUES ($1, 'u', $2, '', $3)`, id, strings.ToUpper(id), c.Market)
			for k, v := range c.Trades {
				row := trade{id: fmt.Sprint(id, "-", k), stock: id, date: v[0].(string), shares: v[1].(float64), price: 5, created: k}
				if len(v) > 2 {
					row.price, row.note = 0, StockNotePrefix
					if v[2] == "已連結" {
						row.note, row.linked = "贈股", id+"-0"
					}
				}
				addTrades(t, s, row)
			}
			for k, v := range c.Recorded {
				testdb.Exec(t, s, `INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend, stock_dividend_shares, note) VALUES ($1, 'u', $2, $3, $4, $5, $6)`,
					fmt.Sprint(id, "-", k), id, v[0], v[1], v[2], v[3])
			}
		}
	}
	w := (&market{replies: replies}).api(t, goDB).Do("u", "POST", api+"/sync", "")
	node := runNode(t, nodeDB, []nodeRequest{{"POST", api + "/sync", ""}}, replies)[0]
	var body any
	if err := json.Unmarshal(w.Body.Bytes(), &body); err != nil {
		t.Fatal(err)
	}
	got, _ := json.Marshal(body)
	answer, _ := json.Marshal(node.Body)
	if w.Code != 200 || node.Status != 200 || string(got) != string(answer) {
		t.Errorf("回應不同\nGo   %d %s\nNode %d %s", w.Code, got, node.Status, answer)
	}
	rowsOf := func(s *store.Store, stock string) string {
		return testdb.One[string](t, s, `SELECT COALESCE(string_agg(concat_ws(' ', date, trim_scale(cash_dividend), trim_scale(stock_dividend_shares)), ', ' ORDER BY date, cash_dividend), '')
			FROM stock_dividends WHERE stock_id = $1`, stock)
	}
	for i, c := range cases {
		id := fmt.Sprintf("r%03d", i)
		expected := strings.Join(want[id], ", ")
		if g, n := rowsOf(goDB, id), rowsOf(nodeDB, id); g != expected || n != expected {
			t.Errorf("%s\nGo   %s\nNode %s\n應為 %s", c.Name, g, n, expected)
		}
	}
	if g, n := dividends(t, goDB), dividends(t, nodeDB); g != n {
		t.Errorf("備註或帳戶不同\nGo\n%s\nNode\n%s", g, n)
	}
}

// 明細暫時查不到的那次什麼都不寫，服務恢復後再同步就寫入正確的現金與配股。
func TestSyncRetriesAfterDetailFailure(t *testing.T) {
	s := testdb.New(t)
	seed(t, s)
	addTrades(t, s, trade{id: "a", stock: "tw2", date: "2026-01-02", shares: 1000, price: 80, account: "sec", created: 1})
	m := &market{replies: map[string]any{twseList: listOf(exRight("115年07月15日", "2881", "9.9", "權息")), twseDetail: 503}}
	h := m.api(t, s)
	h.Want("u", "POST", api+"/sync", "", 200, `{"synced":0,"skipped":1,"needsReview":1,"errors":["2881 2026-07-15 無法取得除權明細，請稍後再同步，或手動新增這次的股利"]}`)
	m.set(twseDetail, detailOf("1.5", "100"), 0)
	h.Want("u", "POST", api+"/sync", "", 200, `{"synced":1,"skipped":0,"needsReview":0,"errors":[]}`)
	if got, want := dividends(t, s), "tw2 2026-07-15 1500 100 sec TWSE自動同步（每股$1.5, 每千股配100股）"; got != want {
		t.Errorf("得到 %s，應為 %s", got, want)
	}
}

// 某一年的清單查不到時，之前的年度照常寫入，之後的年度先不算，並告訴使用者要重試。
func TestSyncListFailureMatchesNode(t *testing.T) {
	broken := exRight("115年03月10日", "2330", "1", "息")
	for name, reply := range map[string]any{
		"503": 503, "空物件": object{}, "資料是空物件": object{"stat": "OK", "data": object{}}, "狀態不認得": object{"stat": "系統忙碌中"},
		"多一欄": listOf(append([]any{"1"}, broken...)), "沒有資料": object{"stat": "很抱歉，沒有符合條件的資料!"},
	} {
		t.Run(name, func(t *testing.T) {
			t.Parallel() // 每個案例都要啟動一次 Node
			goDB, nodeDB := testdb.New(t), testdb.New(t)
			for _, s := range []*store.Store{goDB, nodeDB} {
				seed(t, s)
				addTrades(t, s, trade{id: "a", date: "2024-01-02", shares: 1000, price: 5, account: "sec", created: 1})
			}
			replies := map[string]any{
				"startDate=2024": listOf(exRight("113年07月15日", "2330", "5", "息")), "startDate=2025": reply,
				"startDate=2026": listOf(exRight("115年07月15日", "2330", "7", "息")),
			}
			w := (&market{replies: replies}).api(t, goDB).Do("u", "POST", api+"/sync", "")
			node := runNode(t, nodeDB, []nodeRequest{{"POST", api + "/sync", ""}}, replies)[0]
			answer, rows := `{"synced":1,"skipped":0,"needsReview":0,"errors":["台股 2025 年起的除權息清單查詢失敗，請稍後再同步"]}`, "tw 2024-07-15 5000 0 sec TWSE自動同步（每股$5）"
			if name == "沒有資料" {
				answer, rows = `{"synced":2,"skipped":0,"needsReview":0,"errors":[]}`, rows+"\ntw 2026-07-15 7000 0 sec TWSE自動同步（每股$7）"
			}
			var want any
			_ = json.Unmarshal([]byte(answer), &want)
			if got := strings.TrimSpace(w.Body.String()); got != answer || !reflect.DeepEqual(node.Body, want) {
				t.Errorf("Go %s\nNode %v\n應為 %s", got, node.Body, answer)
			}
			if g, n := dividends(t, goDB), dividends(t, nodeDB); g != rows || n != rows {
				t.Errorf("Go\n%s\nNode\n%s\n應為\n%s", g, n, rows)
			}
		})
	}
}

// 清單的金額或格式異常時不能寫入錯誤的股利，也不能動到已經有的。
func TestSyncBrokenList(t *testing.T) {
	good := exRight("115年07月15日", "2330", "5", "息")
	for name, reply := range map[string]any{
		"多一欄": listOf(append([]any{"1"}, good...)), "金額是 --": listOf(exRight("115年07月15日", "2330", "--", "息")),
		"金額是 X": listOf(exRight("115年07月15日", "2330", "X5", "息")), "金額是全形": listOf(exRight("115年07月15日", "2330", "５.０", "息")),
		"負數": listOf(exRight("115年07月15日", "2330", "-5", "息")), "HTML": "<html>維護中</html>", "空的": "", "資料是空物件": object{"stat": "OK", "data": object{}},
	} {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			s := testdb.New(t)
			seed(t, s)
			addTrades(t, s, trade{id: "a", date: "2026-01-02", shares: 1000, price: 500, created: 1})
			testdb.Exec(t, s, `INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend, note) VALUES ('old', 'u', 'tw', '2026-05-05', 77, '手動')`)
			w := (&market{replies: map[string]any{twseList: reply}}).api(t, s).Do("u", "POST", api+"/sync", "")
			if got := dividends(t, s); w.Code != 200 || got != "tw 2026-05-05 77 0  手動" {
				t.Errorf("%d %s\n%s", w.Code, w.Body, got)
			}
		})
	}
}
