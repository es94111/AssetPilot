package stockfiles

import (
	"encoding/json"
	"fmt"
	"math"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"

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

func TestTradeDuplicatesMatchNode(t *testing.T) {
	type trade struct{ ID, Hash string }
	for i, c := range golden.Load[struct {
		Existing, Rows []trade
		Taken          []string
		Out            []*string
	}](t, "import-duplicates") {
		taken := sourceIDs{}
		for _, id := range c.Taken {
			taken[id] = true
		}
		existing := make([]importedTrade, len(c.Existing))
		for n, e := range c.Existing {
			existing[n] = importedTrade{e.ID, e.Hash}
		}
		seen := newTradeDuplicates(existing, taken)
		for n, row := range c.Rows {
			trade, want := importedTrade{row.ID, row.Hash}, c.Out[n]
			if duplicate := seen.duplicate(trade); duplicate != (want == nil) {
				t.Fatalf("第 %d 筆第 %d 列是否重複得到 %v：%+v", i, n, duplicate, c)
			}
			if want != nil {
				if got := seen.accept(trade); got != *want {
					t.Fatalf("第 %d 筆第 %d 列的識別碼得到 %q，應為 %q", i, n, got, *want)
				}
			}
		}
	}
}

func identicalBuy(extra object) object {
	row := object{"日期": "2026-05-04", "類型": "買進", "股票代號": "2330", "股數": "1000", "成交價": "500", "手續費": "20", "帳戶": "元大"}
	for name, v := range extra {
		row[name] = v
	}
	return row
}

// 同一天用同樣的價格買了兩次，是兩筆真的交易，不論檔案有沒有識別碼都要留下兩筆。
func TestIdenticalTradesAreKept(t *testing.T) {
	timed := func(n int) object {
		return identicalBuy(object{"FIFO 排序時間": fmt.Sprint(1000 + n), "交易 ID": knownID(n)})
	}
	want := []struct {
		name  string
		count int
	}{{"識別碼不同", 2}, {"沒有識別碼", 2}, {"識別碼和內容都相同", 1}}
	for i, got := range importEach(t, []any{timed(1), timed(2)}, []any{identicalBuy(nil), identicalBuy(nil)}, []any{timed(3), timed(3)}) {
		if n := strings.Count(got.trades, "buy"); n != want[i].count {
			t.Errorf("%s應有 %d 筆，得到 %d 筆：%+v", want[i].name, want[i].count, n, got)
		}
	}
}

// 檔案有 2 筆、資料庫有 1 筆時補 1 筆。同一份檔案再匯入幾次都不會多寫。
func TestReimportOnlyAddsMissing(t *testing.T) {
	goDB, nodeDB := testdb.New(t), testdb.New(t)
	for _, user := range []string{"plain", "u", "other"} {
		seed(t, goDB, user)
		seed(t, nodeDB, user)
	}
	plain := []any{identicalBuy(nil), identicalBuy(nil)}
	known := []any{identicalBuy(object{"交易 ID": knownID(1)}), identicalBuy(object{"交易 ID": knownID(2)})}
	var requests []nodeRequest
	var wants []string
	send := func(user, want string, rows []any) {
		requests = append(requests, nodeRequest{user, "POST", tradesPath + "/import", rowsBody(t, rows...)})
		wants = append(wants, want)
	}
	for user, rows := range map[string][]any{"plain": plain, "u": known} {
		send(user, "1 0", rows[:1])
		send(user, "1 1", rows)
		send(user, "0 2", rows)
		send(user, "0 1", rows[1:])
	}
	// 識別碼已經被 u 用掉，other 匯入時會換成新的，重複匯入仍然要認得。
	send("other", "2 0", known)
	send("other", "0 2", known)
	h, node := newAPI(t, goDB), runNode(t, nodeDB, requests)
	for i, q := range requests {
		w := h.Do(q.User, q.Method, q.Path, q.Body)
		for side, body := range map[string][]byte{"Go": w.Body.Bytes(), "Node": node[i].Body} {
			var got importBody
			if err := json.Unmarshal(body, &got); err != nil || fmt.Sprint(got.Imported, got.Skipped) != wants[i] {
				t.Errorf("%s 第 %d 次匯入（%s）得到 %s，應為新增與略過 %s", side, i+1, q.User, body, wants[i])
			}
		}
	}
}

// 匯出再匯入到空的帳本，筆數不變。
func TestRoundTripKeepsIdenticalTrades(t *testing.T) {
	s := testdb.New(t)
	seed(t, s, "u")
	h := newAPI(t, s)
	for range 2 {
		if w := h.Do("u", "POST", tradesPath, `{"stockId":"u-tw","type":"buy","date":"2026-05-04","shares":1000,"price":500,"accountId":"u-sec"}`); w.Code != 201 {
			t.Fatal(w.Code, w.Body)
		}
	}
	file := exportCSV(t, h, "u", tradesPath)
	testdb.Exec(t, s, "DELETE FROM stock_transactions")
	for i, want := range []int{2, 0} {
		if got := importFile(t, h, "u", tradesPath, file); got.Imported != want {
			t.Errorf("第 %d 次匯入 %d 筆，應為 %d 筆", i+1, got.Imported, want)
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

// 自己寫的備註和系統的配股文字開頭相同時，匯出與匯入都不能漏掉這筆交易。
func TestOwnNoteSurvivesRoundTrip(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	seed(t, s, "u")
	h := newAPI(t, s)
	if w := h.Do("u", "POST", tradesPath, `{"stockId":"u-tw","type":"buy","date":"2026-05-04","shares":1000,"price":500,"note":"股票股利配發前先買"}`); w.Code != 201 {
		t.Fatal(w.Code, w.Body)
	}
	file := exportCSV(t, h, "u", tradesPath)
	if len(file) != 2 {
		t.Fatalf("匯出檔應有 1 筆交易，得到 %d 筆", len(file)-1)
	}
	testdb.Exec(t, s, "DELETE FROM stock_transactions")
	if got := importFile(t, h, "u", tradesPath, file); got.Imported != 1 {
		t.Errorf("匯入得到 %+v", got)
	}
	importEach(t, []any{object{"date": "2026-05-04", "type": "buy", "symbol": "2330", "shares": 1000, "price": 500, "note": "股票股利配發前先買"}},
		[]any{object{"date": "2026-05-04", "type": "buy", "symbol": "2330", "shares": 1000, "price": 500, "note": "[DRIP] 股利再投資 | 每股 $500"}})
}

// 贈股不屬於任何股利紀錄，要留在交易的匯出檔裡，才不會兩份檔案都沒有。配股仍由股利匯出負責。
func TestGiftedSharesAreExported(t *testing.T) {
	t.Parallel()
	goDB, nodeDB := testdb.New(t), testdb.New(t)
	for _, s := range []*store.Store{goDB, nodeDB} {
		seed(t, s, "u")
		testdb.Exec(t, s, `INSERT INTO stock_transactions (id, user_id, stock_id, date, type, shares, price, note, created_at) VALUES
			('gift', 'u', 'u-tw', '2023-05-02', 'buy', 10, 0, '抽中', 1), ('legacy', 'u', 'u-tw', '2023-05-03', 'buy', 20, 0, '股票股利配發', 2)`)
		testdb.Exec(t, s, `INSERT INTO stock_dividends (id, user_id, stock_id, date, stock_dividend_shares) VALUES ('d', 'u', 'u-tw', '2023-05-03', 20)`)
	}
	node := runNode(t, nodeDB, []nodeRequest{{"u", "GET", tradesPath + "/export", ""}})[0]
	for side, cells := range map[string][][]string{"Go": exportCSV(t, newAPI(t, goDB), "u", tradesPath), "Node": table(t, node.Type, node.Body)} {
		if len(cells) != 2 || !slices.Contains(cells[1], "抽中") {
			t.Errorf("%s 應只匯出贈股，得到 %q", side, cells)
		}
	}
}

// 單價明確寫 0 的買進是贈股，可以匯入。留白、負數、看不懂的文字與賣出照舊列為錯誤。
func TestFreeBuysCanBeImported(t *testing.T) {
	t.Parallel()
	prices := []struct {
		kind string
		in   any
		ok   bool
	}{
		{"買進", 0, true}, {"買進", "0", true}, {"buy", " 0.00 ", true}, {"買進", ".0", true},
		{"買進", "", false}, {"買進", nil, false}, {"買進", "  ", false}, {"買進", "免費", false}, {"買進", "-0", false}, {"買進", -1, false}, {"買進", "0x0", false}, {"買進", "0元", false}, {"買進", false, false},
		{"賣出", 0, false}, {"賣出", "0", false}, {"股利", "0", false},
	}
	var cases [][]any
	for _, p := range prices {
		cases = append(cases, []any{object{"date": "2023-05-02", "type": p.kind, "symbol": "2330", "shares": 10, "price": p.in, "note": "股票股利配發的贈品"}})
	}
	for i, got := range importEach(t, cases...) {
		if want := map[bool]string{true: "2023-05-02 buy 10 0 手續費 0 稅 0", false: "沒有"}[prices[i].ok]; got.trades != want {
			t.Errorf("%s 單價 %#v 得到 %+v，應為 %s", prices[i].kind, prices[i].in, got, want)
		}
	}
}

// 贈股匯出再匯入另一個帳本，單價、股數、日期、備註、帳戶與排序時間都相同，可以修改與刪除，重複匯入不會多一筆。
func TestGiftedSharesRoundTrip(t *testing.T) {
	const stored = `SELECT string_agg(concat_ws(' ', t.id, s.symbol, date, type, trim_scale(t.shares), trim_scale(price), trim_scale(fee), t.account_id, note, t.created_at), ', ' ORDER BY t.id) FROM stock_transactions t JOIN stocks s ON s.id = t.stock_id`
	for _, format := range []string{"csv", "xlsx"} {
		t.Run(format, func(t *testing.T) {
			t.Parallel()
			from, goDB, nodeDB := testdb.New(t), testdb.New(t), testdb.New(t)
			for _, s := range []*store.Store{from, goDB, nodeDB} {
				seed(t, s, "u")
			}
			testdb.Exec(t, from, `INSERT INTO stock_transactions (id, user_id, stock_id, date, type, shares, price, fee, tax, account_id, note, created_at, tax_auto_calculated, day_trade) VALUES
				($1, 'u', 'u-tw', '2023-05-02', 'buy', 10, 0, 0, 0, 'u-sec', '股票股利配發給員工的', 1700000000001, 1, 0), ($2, 'u', 'u-us', '2023-05-02', 'buy', 0.25, 0, 0, 0, '', '', 1700000000002, 1, 0)`, knownID(1), knownID(2))
			want := testdb.One[string](t, from, stored)
			w := newAPI(t, from).Do("u", "GET", tradesPath+"/export?format="+format, "")
			body := rowsBody(t, toRows(asTyped(t, table(t, w.Header().Get("Content-Type"), w.Body.Bytes())))...)
			send := nodeRequest{"u", "POST", tradesPath + "/import", body}
			node := runNode(t, nodeDB, []nodeRequest{send, send})
			h := newAPI(t, goDB)
			for i, counts := range []string{`{"imported":2,"skipped":0,`, `{"imported":0,"skipped":2,`} {
				w := h.Do("u", "POST", send.Path, send.Body)
				if !strings.HasPrefix(w.Body.String(), counts) || !strings.HasPrefix(string(node[i].Body), counts) {
					t.Errorf("第 %d 次匯入 Go %s，Node %s", i+1, w.Body, node[i].Body)
				}
			}
			for side, s := range map[string]*store.Store{"Go": goDB, "Node": nodeDB} {
				if got := testdb.One[string](t, s, stored); got != want {
					t.Errorf("%s 匯入後\n%s\n應為\n%s", side, got, want)
				}
			}
			if w := h.Do("u", "PUT", tradesPath+"/"+knownID(1), `{"date":"2023-05-03","type":"buy","shares":11,"price":0,"note":"改過"}`); w.Code != 200 {
				t.Errorf("還原後不能修改：%d %s", w.Code, w.Body)
			}
			if w := h.Do("u", "DELETE", tradesPath+"/"+knownID(1), ""); w.Code != 200 {
				t.Errorf("還原後不能刪除：%d %s", w.Code, w.Body)
			}
		})
	}
}

// asTyped 把 table 讀出的 Excel 內容換成使用者匯入時的文字：日期與時間由序號換回來。CSV 原樣不動。
func asTyped(t *testing.T, cells [][]string) [][]string {
	t.Helper()
	for _, line := range cells[1:] {
		for i, name := range cells[0] {
			value, isNumber := strings.CutPrefix(line[i], "#")
			if !isNumber {
				continue
			}
			value, _, _ = strings.Cut(value, " ")
			n, err := strconv.ParseFloat(value, 64)
			if err != nil {
				t.Fatal(err)
			}
			switch {
			case name == "日期":
				value = time.UnixMilli(0).UTC().AddDate(0, 0, int(n)-25569).Format(time.DateOnly)
			case strings.HasSuffix(name, "時間"):
				value = strconv.FormatInt(int64(math.Round((n-25569)*86_400_000)), 10)
			}
			line[i] = value
		}
	}
	return cells
}
