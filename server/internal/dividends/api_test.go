package dividends

import (
	"encoding/json"
	"fmt"
	"net/http/httptest"
	"regexp"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const api = "/api/stock-dividends"

func ledger(t testing.TB) (*store.Store, *testapi.API) {
	t.Helper()
	s := testdb.New(t)
	seed(t, s)
	return s, testapi.New(t, s, Register)
}

// create 新增一筆股利，回傳識別碼與兩筆合成買進的識別碼。
func create(t testing.TB, h *testapi.API, body string) (id, stockBuy, dripBuy string) {
	t.Helper()
	got := testapi.Read[createdBody](t, h.Do("u", "POST", api, body), 201)
	return got.ID, value(got.StockBuyID), value(got.DripBuyID)
}

const full = `{"stockId":"tw","date":"2026/1/5","cashDividend":1000,"stockDividendShares":"10","accountId":"sec","note":"備註","reinvest":true,"reinvestShares":5,"reinvestPrice":200}`

func TestCreate(t *testing.T) {
	s, h := ledger(t)
	id, stockBuy, dripBuy := create(t, h, full)
	if got, want := buys(t, s, id), "2026-01-05 10@0 空 [SYNTH] 股票股利配發 | 備註 / 2026-01-05 5@200 sec [DRIP] 股利再投資 | 每股 $200 | 備註"; got != want {
		t.Errorf("合成買進\n得到 %s\n應為 %s", got, want)
	}
	if got := testdb.One[string](t, s, `SELECT string_agg(id, ' ' ORDER BY created_at) FROM stock_transactions`); got != stockBuy+" "+dripBuy {
		t.Errorf("回傳的識別碼和資料庫不同：%s", got)
	}
	// 只有現金時沒有合成買進，兩個識別碼是 null。
	w := h.Do("u", "POST", api, `{"stockId":"tw","date":"2026-01-06","cashDividend":"12.5","accountId":"bank"}`)
	if got := regexp.MustCompile(`"id":"[^"]+"`).ReplaceAllString(w.Body.String(), `"id":"新"`); w.Code != 201 || got != `{"id":"新","synthTxId":null,"dripTxId":null}` {
		t.Errorf("得到 %d %s", w.Code, got)
	}
	if got := rows(t, s); got != "2 2" {
		t.Errorf("共 %s", got)
	}
}

// 時鐘完全不動時，同一次寫入的三筆仍各差一毫秒，而且股票股利在前。
func TestCreateWithFrozenClock(t *testing.T) {
	s := testdb.New(t)
	seed(t, s)
	h := testapi.New(t, s, func(rt *httpapi.Router, d *core.Deps) {
		d.Now = func() time.Time { return testapi.Start }
		Register(rt, d)
	})
	id, _, _ := create(t, h, full)
	got := testdb.One[string](t, s, `SELECT string_agg((created_at - $2)::text || ' ' || left(note, 7), ' / ' ORDER BY created_at)
		FROM (SELECT created_at, '股利' AS note FROM stock_dividends WHERE id = $1 UNION ALL
			SELECT created_at, note FROM stock_transactions WHERE linked_dividend_id = $1) x`, id, testapi.Start.UnixMilli())
	if want := "0 股利 / 1 [SYNTH] / 2 [DRIP] "; got != want {
		t.Errorf("得到 %q，應為 %q", got, want)
	}
}

func TestCreateRejects(t *testing.T) {
	s, h := ledger(t)
	for _, c := range []struct{ change, message string }{
		{`{"stockId":""}`, "必填欄位未填"},
		{`{"date":"2026-02-30"}`, "必填欄位未填"},
		{`{"date":"","cashDividend":-1}`, "必填欄位未填"},
		{`{"cashDividend":-1}`, "股利不可為負"},
		{`{"cashDividend":"abc"}`, "股利不可為負"},
		{`{"stockDividendShares":"1e999"}`, "股利不可為負"},
		{`{"cashDividend":0,"stockDividendShares":null}`, "現金股利與股票股利至少填一項"},
		{`{"stockId":"missing","accountId":""}`, "股票不存在"},
		{`{"stockId":"foreign"}`, "股票不存在"},
		{`{"accountId":""}`, "入款帳戶為必填（含現金股利時）"},
		{`{"accountId":"theirs"}`, "帳戶不存在或無權限"},
		{`{"accountId":"theirs","cashDividend":0}`, "帳戶不存在或無權限"},
		{`{"accountId":{}}`, "帳戶不存在或無權限"},
	} {
		body := map[string]any{}
		for _, text := range []string{full, c.change} {
			if err := json.Unmarshal([]byte(text), &body); err != nil {
				t.Fatal(err)
			}
		}
		b, _ := json.Marshal(body)
		h.Want("u", "POST", api, string(b), 400, `{"error":"`+c.message+`"}`)
	}
	// 再投資的檢查沿用 stocks.ValidateDrip，這裡只確認有接上，而且拒絕時整筆都沒有寫入。
	for _, change := range []string{`"reinvestShares":5`, `"reinvestPrice":200`} {
		if w := h.Do("u", "POST", api, strings.Replace(full, change, change[:strings.Index(change, ":")]+`:0`, 1)); w.Code != 400 {
			t.Errorf("%s：得到 %d %s", change, w.Code, w.Body)
		}
	}
	if got := rows(t, s); got != "0 0" {
		t.Errorf("被拒絕的請求留下了資料：%s", got)
	}
}

// 修改會刪掉並重建合成買進，但識別碼與建立時間要沿用。
func TestUpdateKeepsBuys(t *testing.T) {
	s, h := ledger(t)
	id, stockBuy, dripBuy := create(t, h, full)
	stamp := func() string {
		return testdb.One[string](t, s, `SELECT COALESCE(string_agg(id || '@' || created_at, ' ' ORDER BY created_at), '') FROM stock_transactions WHERE linked_dividend_id = $1`, id)
	}
	before := stamp()
	put := func(body, want string) {
		t.Helper()
		h.Want("u", "PUT", api+"/"+id, body, 200, `{"ok":true}`)
		if got := buys(t, s, id); got != want {
			t.Errorf("合成買進\n得到 %s\n應為 %s", got, want)
		}
	}
	put(`{"date":"2026-01-07","cashDividend":600,"stockDividendShares":8,"accountId":"bank","note":"改","reinvestShares":3}`,
		"2026-01-07 8@0 bank [SYNTH] 股票股利配發 | 改 / 2026-01-07 3@200 bank [DRIP] 股利再投資 | 每股 $200 | 改")
	if got := stamp(); got != before || !strings.Contains(got, stockBuy) || !strings.Contains(got, dripBuy) {
		t.Errorf("識別碼或建立時間改變：%s，原本是 %s", got, before)
	}
	// 取消再投資與股票股利時，合成買進要一起消失；之後加回來則是新的一筆。
	put(`{"date":"2026-01-07","cashDividend":600,"stockDividendShares":8,"reinvest":false}`, "2026-01-07 8@0 空 [SYNTH] 股票股利配發 |")
	put(`{"date":"2026-01-07","cashDividend":600}`, "")
	put(`{"date":"2026-01-07","cashDividend":600,"stockDividendShares":2,"accountId":"sec"}`, "2026-01-07 2@0 sec [SYNTH] 股票股利配發 |")
	if got := stamp(); strings.Contains(got, stockBuy) {
		t.Errorf("已經刪除的識別碼又出現：%s", got)
	}
	if got := rows(t, s); got != "1 1" {
		t.Errorf("共 %s", got)
	}
}

func TestUpdateRejects(t *testing.T) {
	s, h := ledger(t)
	id, _, _ := create(t, h, full)
	addTrades(t, s, trade{id: "sell", date: "2026-01-08", shares: -15, price: 1})
	before := buys(t, s, id)
	const ok = `"date":"2026-01-05","cashDividend":1000,"stockDividendShares":10`
	for _, c := range []struct {
		target, body string
		status       int
		message      string
	}{
		{id, `{"date":"bad","cashDividend":-1}`, 400, "日期格式無效"},
		{id, `{"date":"2026-01-05","cashDividend":-1}`, 400, "股利必須為有限且不可為負的數值"},
		{"missing", `{` + ok + `,"accountId":"theirs"}`, 400, "帳戶不存在或無權限"}, // 先檢查帳戶
		{"missing", `{` + ok + `}`, 404, "股利紀錄不存在"},
		{id, `{"date":"2026-01-05","cashDividend":1000,"stockDividendShares":9.5}`, 400, "此股利變更會造成 2026-01-08 持有量為負 (預期 -0.5 股)"},
		{id, `{"date":"2026-01-09","cashDividend":1000,"stockDividendShares":10}`, 400, "此股利變更會造成 2026-01-08 持有量為負 (預期 -15 股)"},
	} {
		h.Want("u", "PUT", api+"/"+c.target, c.body, c.status, `{"error":"`+c.message+`"}`)
	}
	h.Want("other", "PUT", api+"/"+id, `{`+ok+`}`, 404, `{"error":"股利紀錄不存在"}`)
	if got := buys(t, s, id); got != before {
		t.Errorf("被拒絕的修改留下了變更：%s", got)
	}
}

func TestDelete(t *testing.T) {
	s, h := ledger(t)
	id, _, _ := create(t, h, full)
	addTrades(t, s, trade{id: "sell", date: "2026-01-08", shares: -1, price: 1})
	h.Want("u", "DELETE", api+"/"+id, "", 409, `{"error":"刪除此股利會造成 2026-01-08 持有量為負 (預期 -1 股)"}`)
	h.Want("other", "DELETE", api+"/"+id, "", 404, `{"error":"股利紀錄不存在"}`)
	h.Want("u", "DELETE", api+"/missing", "", 404, `{"error":"股利紀錄不存在"}`)
	if got := rows(t, s); got != "1 3" {
		t.Errorf("被拒絕的刪除改變了資料：%s", got)
	}
	testdb.Exec(t, s, `DELETE FROM stock_transactions WHERE id = 'sell'`)
	h.Want("u", "DELETE", api+"/"+id, "", 200, `{"ok":true,"linkedTransactionDeleted":true,"dripTransactionDeleted":true}`)
	cash, _, _ := create(t, h, `{"stockId":"tw","date":"2026-01-05","cashDividend":5,"accountId":"sec"}`)
	h.Want("u", "DELETE", api+"/"+cash, "", 200, `{"ok":true,"linkedTransactionDeleted":false,"dripTransactionDeleted":false}`)
	if got := rows(t, s); got != "0 0" {
		t.Errorf("刪除後還有 %s", got)
	}
}

// 批次刪除看的是整批刪完的結果，任何一檔不行就全部不刪。
func TestBatchDelete(t *testing.T) {
	s, h := ledger(t)
	shares := func(stock, date string, n int) string {
		id, _, _ := create(t, h, fmt.Sprintf(`{"stockId":%q,"date":%q,"stockDividendShares":%d}`, stock, date, n))
		return id
	}
	a, b, c := shares("tw", "2026-01-05", 10), shares("tw", "2026-01-06", 10), shares("tw2", "2026-01-05", 4)
	addTrades(t, s, trade{id: "sell", date: "2026-01-08", shares: -10, price: 1})
	batch := func(ids ...string) string {
		b, _ := json.Marshal(map[string]any{"ids": ids})
		return string(b)
	}
	for _, body := range []string{``, `{}`, `{"ids":[]}`, `{"ids":"` + a + `"}`} {
		h.Want("u", "POST", api+"/batch-delete", body, 400, `{"error":"請選擇要刪除的紀錄"}`)
	}
	h.Want("u", "POST", api+"/batch-delete", batch(c, a, b), 409, `{"error":"批次刪除會造成 2026-01-08 持有量為負 (預期 -10 股)"}`)
	h.Want("other", "POST", api+"/batch-delete", batch(a, b, c), 200, `{"deleted":0,"linkedDeleted":0}`)
	if got := rows(t, s); got != "3 4" {
		t.Fatalf("被拒絕的批次改變了資料：%s", got)
	}
	h.Want("u", "POST", api+"/batch-delete", batch(a, "missing", a, c), 200, `{"deleted":2,"linkedDeleted":2}`)
	if got := rows(t, s); got != "1 2" {
		t.Errorf("批次刪除後是 %s", got)
	}
}

// 三種寫入的最後一步失敗時，前面的步驟都要還原。
func TestWritesAreAllOrNothing(t *testing.T) {
	s, h := ledger(t)
	id, _, _ := create(t, h, full)
	before := buys(t, s, id)
	testdb.Exec(t, s, `CREATE FUNCTION fail() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN RAISE EXCEPTION ''測試用的失敗''; END'`)
	for _, c := range []struct{ trigger, method, path, body string }{
		{`BEFORE INSERT ON stock_transactions FOR EACH ROW WHEN (NEW.note LIKE '[DRIP]%')`, "POST", "", full},
		{`BEFORE INSERT ON stock_transactions FOR EACH ROW WHEN (NEW.note LIKE '[DRIP]%')`, "PUT", "/" + id, `{"date":"2026-01-06","cashDividend":1000,"stockDividendShares":3}`},
		{`BEFORE DELETE ON stock_dividends FOR EACH ROW`, "DELETE", "/" + id, ""},
		{`BEFORE DELETE ON stock_dividends FOR EACH ROW`, "POST", "/batch-delete", `{"ids":["` + id + `"]}`},
	} {
		table := "stock_transactions"
		if strings.Contains(c.trigger, "stock_dividends") {
			table = "stock_dividends"
		}
		testdb.Exec(t, s, `CREATE TRIGGER fail `+c.trigger+` EXECUTE FUNCTION fail()`)
		if w := h.Do("u", c.method, api+c.path, c.body); w.Code != 500 {
			t.Errorf("%s %s 得到 %d %s", c.method, c.path, w.Code, w.Body)
		}
		testdb.Exec(t, s, `DROP TRIGGER fail ON `+table)
		if got := rows(t, s) + buys(t, s, id); got != "1 2"+before {
			t.Fatalf("%s %s 失敗後的資料不同：%s", c.method, c.path, got)
		}
	}
}

func TestList(t *testing.T) {
	s, h := ledger(t)
	for i, v := range [][2]string{{"tw", "2026-01-05"}, {"us", "2026-01-06"}, {"tw2", "2026-01-07"}} {
		testdb.Exec(t, s, `INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend, stock_dividend_shares, account_id, note, created_at)
			VALUES ($1, 'u', $2, $3, $4, 0.5, 'sec', '備註', 7)`, fmt.Sprint("d", i), v[0], v[1], 30-i*10)
	}
	testdb.Exec(t, s, `INSERT INTO stock_dividends (id, user_id, stock_id, date) VALUES ('theirs', 'other', 'foreign', '2026-01-05')`)
	list := func(query string) string {
		t.Helper()
		w := h.Do("u", "GET", api+query, "")
		if w.Code != 200 {
			return fmt.Sprint(w.Code)
		}
		return strings.Join(regexp.MustCompile(`"id":"(\w+)"|"(total|page|totalPages)":\d+`).FindAllString(w.Body.String(), -1), " ")
	}
	ids := func(n ...int) string {
		out := make([]string, len(n))
		for i, v := range n {
			out[i] = fmt.Sprintf(`"id":"d%d"`, v)
		}
		return strings.Join(out, " ")
	}
	for query, want := range map[string]string{
		"":                                      ids(2, 1, 0),
		"?sortDir=asc":                          ids(0, 1, 2),
		"?sortDir=ASC":                          ids(2, 1, 0),
		"?sortBy=symbol&sortDir=asc":            ids(0, 2, 1),
		"?sortBy=cash_dividend":                 ids(0, 1, 2),
		"?sortBy=note;drop":                     ids(2, 1, 0),
		"?stockId=tw":                           ids(0),
		"?stockId=foreign":                      "",
		"?stockId=tw;x":                         "", // 分號是內容的一部分，不能讓篩選條件消失
		"?stockId=%zz":                          "",
		"?dateFrom=2026/1/6":                    ids(2, 1),
		"?dateTo=20260106":                      ids(1, 0),
		"?dateFrom=bad":                         ids(2, 1, 0),
		"?dateTo=bad":                           "",
		"?page=1":                               ids(2, 1, 0),
		"?page=1&pageSize=2":                    ids(2, 1) + ` "total":3 "page":1 "totalPages":2`,
		"?page=2x&pageSize=2.9":                 ids(0) + ` "total":3 "page":2 "totalPages":2`,
		"?page=-3&pageSize=0":                   ids(2) + ` "total":3 "page":1 "totalPages":3`,
		"?page=9&pageSize=5":                    `"total":3 "page":9 "totalPages":1`,
		"?page=1&pageSize=5&stockId=none":       `"total":0 "page":1 "totalPages":0`,
		"?page=x&pageSize=2":                    "500",
		"?page=1&pageSize=x":                    "500",
		"?page=99999999999999999999&pageSize=2": "500",
	} {
		if got := list(query); got != want {
			t.Errorf("%s\n得到 %s\n應為 %s", query, got, want)
		}
	}
	// 欄位和順序由資料表決定，後面接股票的四個欄位。
	columns := testdb.One[string](t, s, `SELECT string_agg(column_name, ' ' ORDER BY ordinal_position) FROM information_schema.columns
		WHERE table_schema = 'public' AND table_name = 'stock_dividends'`) + " symbol stock_name market currency"
	w := h.Do("u", "GET", api+"?stockId=tw", "")
	if got := strings.Join(keys(w), " "); got != columns {
		t.Errorf("欄位\n得到 %s\n應為 %s", got, columns)
	}
	row := testapi.Read[[]map[string]any](t, w, 200)[0]
	for key, want := range map[string]any{"cash_dividend": 30.0, "stock_dividend_shares": 0.5, "created_at": 7.0, "symbol": "2330", "stock_name": "名稱2330", "market": "TW", "currency": "TWD"} {
		if row[key] != want {
			t.Errorf("%s 得到 %v，應為 %v", key, row[key], want)
		}
	}
	for _, c := range [][2]string{{"GET", ""}, {"POST", ""}, {"PUT", "/d0"}, {"DELETE", "/d0"}, {"POST", "/batch-delete"}, {"POST", "/sync"}} {
		h.Want("", c[0], api+c[1], "", 401, `{"error":"未登入"}`)
	}
}

// keys 依原本的順序列出第一筆資料的欄位。
func keys(w *httptest.ResponseRecorder) (out []string) {
	for _, m := range regexp.MustCompile(`"(\w+)":`).FindAllStringSubmatch(w.Body.String(), -1) {
		out = append(out, m[1])
	}
	return out
}

// 舊版升級上來的資料庫，新增時每一欄都要有值，不能靠資料表的預設值。
func TestWritesEveryColumn(t *testing.T) {
	s, h := ledger(t)
	for _, table := range []string{"stock_dividends", "stock_transactions"} {
		testdb.Exec(t, s, `DO $$ DECLARE c text; BEGIN
			FOR c IN SELECT column_name FROM information_schema.columns WHERE table_schema = 'public' AND table_name = '`+table+`' AND column_name <> 'account_id' LOOP
				EXECUTE format('ALTER TABLE `+table+` ALTER COLUMN %I DROP DEFAULT, ALTER COLUMN %I SET NOT NULL', c, c);
			END LOOP; END $$`)
	}
	id, _, _ := create(t, h, full)
	h.Want("u", "PUT", api+"/"+id, `{"date":"2026-01-06","cashDividend":1000,"stockDividendShares":3}`, 200, `{"ok":true}`)
}

// 同一天有很多檔除息，其中一筆修改過（資料的實體順序會改變），逐頁讀取仍然每一筆剛好出現一次。
func TestPagesAreStable(t *testing.T) {
	s, h := ledger(t)
	testdb.Exec(t, s, `INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend, created_at)
		SELECT 'd' || n, 'u', 'tw', '2026-07-01', n, n % 3 FROM generate_series(1, 9) n`)
	want := "d8 d5 d2 d7 d4 d1 d9 d6 d3"
	for _, changed := range []string{"", "d5", "d9"} {
		testdb.Exec(t, s, "UPDATE stock_dividends SET note = '改過' WHERE id = $1", changed)
		var got []string
		for page := range 5 {
			body := testapi.Read[struct{ Data []struct{ ID string } }](t, h.Do("u", "GET", fmt.Sprintf(api+"?page=%d&pageSize=2", page+1), ""), 200)
			for _, d := range body.Data {
				got = append(got, d.ID)
			}
		}
		if strings.Join(got, " ") != want {
			t.Errorf("修改 %q 之後得到 %v，應為 %s", changed, got, want)
		}
	}
}
