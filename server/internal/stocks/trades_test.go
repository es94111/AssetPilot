package stocks

import (
	"encoding/json"
	"fmt"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const day = "2026-01-05"

func ledgerWith(t *testing.T, s *store.Store) *testapi.API {
	t.Helper()
	testdb.User(t, s, "u")
	testdb.User(t, s, "other")
	addStock(t, s, "u", "tw", "TW", "stock")
	addStock(t, s, "u", "etf", "TW", "etf")
	addStock(t, s, "u", "us", "US", "stock")
	addStock(t, s, "other", "foreign", "TW", "stock")
	addAccount(t, s, "u", "sec", "securities", "證券帳戶")
	addAccount(t, s, "u", "bank", "bank", "銀行")
	addAccount(t, s, "other", "theirs", "securities", "證券帳戶")
	return testapi.New(t, s, RegisterTrades)
}

func body(stock, kind, date string, shares any, extra string) string {
	b, _ := json.Marshal(shares)
	return fmt.Sprintf(`{"stockId":%q,"type":%q,"date":%q,"shares":%s,"price":100%s}`, stock, kind, date, b, extra)
}

func expect(t *testing.T, w *httptest.ResponseRecorder, status int, message string) {
	t.Helper()
	var got struct {
		Error string `json:"error"`
	}
	if err := json.Unmarshal(w.Body.Bytes(), &got); err != nil || w.Code != status || got.Error != message {
		t.Errorf("得到 %d %s，應為 %d %s", w.Code, w.Body, status, message)
	}
}

func created(t *testing.T, w *httptest.ResponseRecorder) string {
	t.Helper()
	var got struct {
		ID string `json:"id"`
	}
	if err := json.Unmarshal(w.Body.Bytes(), &got); err != nil || w.Code != 201 || got.ID == "" {
		t.Fatalf("新增失敗：%d %s", w.Code, w.Body)
	}
	return got.ID
}

const trades = "/api/stock-transactions"

// 對應 C1、C2：當沖的稅率、資格，以及每一種拒絕的先後。
func TestDayTradeSale(t *testing.T) {
	s := testdb.New(t)
	h := ledgerWith(t, s)
	flag := `,"dayTrade":true,"accountId":"sec"`
	expect(t, send(t, h, "POST", trades, body("etf", "sell", day, 1, flag)), 400, "現股當沖僅適用台股一般股票（ETF／權證不適用）")
	expect(t, send(t, h, "POST", trades, body("us", "sell", day, 1, flag)), 400, "現股當沖僅適用台股一般股票（ETF／權證不適用）")
	expect(t, send(t, h, "POST", trades, body("tw", "sell", "2028-01-03", 1, flag)), 400, "現股當沖僅適用台股一般股票（ETF／權證不適用）")
	expect(t, send(t, h, "POST", trades, body("tw", "buy", day, 1, flag)), 400, "現股當沖標記僅適用於賣出交易")
	expect(t, send(t, h, "POST", trades, body("tw", "sell", day, 1, `,"dayTrade":true`)), 400, "現股當沖需指定證券帳戶類型的帳戶")
	expect(t, send(t, h, "POST", trades, body("tw", "sell", day, 1, `,"dayTrade":true,"accountId":"bank"`)), 400, "現股當沖需指定證券帳戶類型的帳戶")
	expect(t, send(t, h, "POST", trades, body("tw", "sell", day, 1, `,"dayTrade":true,"accountId":"theirs"`)), 400, "帳戶不存在或無權限")
	expect(t, send(t, h, "POST", trades, body("tw", "sell", day, 1, flag)), 400, "現股當沖需有同帳戶、同日、同標的且股數足夠的現款買進交易")

	// 前一天的買進、其他帳戶和配股都不能抵用當沖。
	addTrades(t, s, "u",
		row{id: "old", stock: "tw", date: "2026-01-02", kind: "buy", shares: 1000, price: 1, account: "sec"},
		row{id: "gift", stock: "tw", date: day, kind: "buy", shares: 1000, account: "sec", note: "[SYNTH] 股票股利配發"},
		row{id: "cash", stock: "tw", date: day, kind: "buy", shares: 1000, price: 1, account: "sec"})
	id := created(t, send(t, h, "POST", trades, body("tw", "sell", day, 1000, flag)))
	if tax := testdb.One[string](t, s, "SELECT day_trade || ' ' || tax || ' ' || fee || ' ' || tax_auto_calculated FROM stock_transactions WHERE id = $1", id); tax != "1 150 142 1" {
		t.Errorf("當沖標記、稅、手續費與自動計算得到 %s", tax)
	}
	expect(t, send(t, h, "POST", trades, body("tw", "sell", day, 1, `,"accountId":"sec"`)), 400, "此賣出會使同日現股當沖賣出超出現款買進股數")
	created(t, send(t, h, "POST", trades, body("tw", "sell", day, 1, `,"accountId":"bank"`)))

	// 對應 C7：當沖賣出還在時，不能刪掉或改掉它需要的買進。
	expect(t, send(t, h, "PUT", trades+"/cash", body("tw", "buy", day, 999, "")), 400, "此修改會使同日現股當沖賣出超出現款買進股數")
	expect(t, send(t, h, "DELETE", trades+"/cash", ""), 400, "不可刪除此交易，因為它是現股當沖賣出的必要同日買進數量")
	expect(t, send(t, h, "POST", trades+"/batch-delete", `{"ids":["cash"]}`), 400, "不可刪除這些交易，因為它們包含現股當沖賣出的必要同日買進數量")

	// 對應 C3：手動填的稅不會因為標記改變而重算，留空才重算。
	tax := func() string {
		return testdb.One[string](t, s, "SELECT day_trade || ' ' || tax || ' ' || tax_auto_calculated FROM stock_transactions WHERE id = $1", id)
	}
	for _, c := range []struct{ extra, want string }{
		{`,"dayTrade":false`, "0 300 1"}, {`,"dayTrade":true,"tax":7`, "1 7 0"}, {``, "1 150 1"}, {`,"dayTrade":false,"tax":"7"`, "0 7 0"},
	} {
		if w := send(t, h, "PUT", trades+"/"+id, body("tw", "sell", day, 1000, c.extra)); w.Code != 200 || w.Body.String() != `{"ok":true}` || tax() != c.want {
			t.Errorf("%s 得到 %d %s，存了 %s，應為 %s", c.extra, w.Code, w.Body, tax(), c.want)
		}
	}
	// 對應 C6：舊版 App 沒有送 dayTrade，把當沖賣出改成買進時要清掉標記。
	send(t, h, "PUT", trades+"/"+id, body("tw", "sell", day, 1000, `,"dayTrade":true`))
	if w := send(t, h, "PUT", trades+"/"+id, body("tw", "buy", day, 1000, "")); w.Code != 200 || tax() != "0 0 1" {
		t.Errorf("改成買進得到 %d %s，存了 %s", w.Code, w.Body, tax())
	}
}

// STK-03：補登較早的賣出，或修改買進，造成後面的日子賣超時要拒絕並指出日期。
func TestHoldingsStayPositive(t *testing.T) {
	s := testdb.New(t)
	h := ledgerWith(t, s)
	addTrades(t, s, "u",
		row{id: "buy", stock: "tw", date: "2026-01-02", kind: "buy", shares: 100, price: 1},
		row{id: "sell", stock: "tw", date: "2026-01-06", kind: "sell", shares: 60, price: 1},
		row{id: "later", stock: "tw", date: "2026-01-07", kind: "buy", shares: 500, price: 1},
		row{id: "drip", stock: "us", date: "2026-01-02", kind: "buy", shares: 0.3, price: 1, note: "[DRIP] 股利再投資"})
	expect(t, send(t, h, "POST", trades, body("tw", "sell", day, 101, "")), 400, "賣出股數不可超過 2026-01-05 當下持有 (100 股)")
	expect(t, send(t, h, "POST", trades, body("tw", "sell", day, 50, "")), 400, "此交易會造成 2026-01-06 持有量為負 (預期 -10 股)")
	expect(t, send(t, h, "PUT", trades+"/buy", body("tw", "buy", "2026-01-02", 10, "")), 400, "此修改會造成 2026-01-06 持有量為負 (預期 -50 股)")
	expect(t, send(t, h, "PUT", trades+"/buy", body("tw", "sell", "2026-01-02", 10, "")), 400, "此修改會造成 2026-01-02 持有量為負 (預期 -10 股)")
	expect(t, send(t, h, "DELETE", trades+"/buy", ""), 400, "刪除會造成 2026-01-06 持有量為負")
	expect(t, send(t, h, "POST", trades+"/batch-delete", `{"ids":["later","buy"]}`), 400, "刪除會造成 2026-01-06 持有量為負")

	// STK-06：美股可以有小數股，台股不行。
	expect(t, send(t, h, "POST", trades, body("tw", "buy", day, 1.5, "")), 400, "股數必須為整數")
	created(t, send(t, h, "POST", trades, body("us", "buy", day, "0.25", "")))
	expect(t, send(t, h, "POST", trades, body("us", "sell", day, 0.6, "")), 400, "賣出股數不可超過 2026-01-05 當下持有 (0.55 股)")

	// 對應 C4、D6：股利產生的買進只能從股利紀錄處理。
	expect(t, send(t, h, "PUT", trades+"/drip", body("us", "buy", day, 1, "")), 400, "股利合成交易必須透過編輯或刪除對應股利紀錄處理")
	expect(t, send(t, h, "DELETE", trades+"/drip", ""), 400, "股利合成交易必須透過刪除對應股利紀錄連動處理，請至「股利紀錄」頁刪除")
	expect(t, send(t, h, "POST", trades+"/batch-delete", `{"ids":["buy","drip"]}`), 400,
		"股票股利／股利再投資的合成交易必須透過刪除對應股利紀錄連動處理，請至「股利紀錄」頁刪除")
	if n := testdb.One[int](t, s, "SELECT count(*) FROM stock_transactions"); n != 5 {
		t.Errorf("拒絕的請求不可留下資料，現在有 %d 筆", n)
	}
	if w := send(t, h, "POST", trades+"/batch-delete", `{"ids":["buy","sell","later","buy","missing",null,7]}`); w.Code != 200 || w.Body.String() != `{"deleted":3}` {
		t.Errorf("合法的整批刪除得到 %d %s", w.Code, w.Body)
	}
}

// 把買進改到更晚的日期時，Node 只檢查新日期之後的持股，中間那幾天變成負數仍會放行。
// 這是 Node 原有的問題，先維持相同行為。兩邊一起修正時要改這個測試。
func TestMovingBuyLaterFollowsNode(t *testing.T) {
	s := testdb.New(t)
	h := ledgerWith(t, s)
	addTrades(t, s, "u",
		row{id: "buy", stock: "tw", date: "2026-01-02", kind: "buy", shares: 100, price: 1},
		row{id: "sell", stock: "tw", date: "2026-01-06", kind: "sell", shares: 60, price: 1})
	if w := send(t, h, "PUT", trades+"/buy", body("tw", "buy", "2026-01-07", 100, "")); w.Code != 200 {
		t.Errorf("得到 %d %s", w.Code, w.Body)
	}
	expect(t, send(t, h, "PUT", trades+"/buy", body("tw", "buy", "2026-01-07", 59, "")), 400, "此修改會造成 2026-01-07 持有量為負 (預期 -1 股)")
}

// 多個欄位都錯時只回報第一個，順序和 Node 相同。
func TestTradeInputOrder(t *testing.T) {
	s := testdb.New(t)
	h := ledgerWith(t, s)
	addTrades(t, s, "u", row{id: "mine", stock: "tw", date: day, kind: "buy", shares: 1, price: 1})
	addTrades(t, s, "other", row{id: "hidden", stock: "foreign", date: day, kind: "buy", shares: 1, price: 1})
	for _, c := range []struct{ body, post, put string }{
		{`bad`, "必填欄位未填", "日期格式無效"},
		{`{"date":"2026-02-30","type":"x"}`, "必填欄位未填", "日期格式無效"},
		{`{"stockId":"no","date":20260105,"type":"x","shares":-1,"price":-1}`, "交易類型無效", "交易類型無效"},
		{`{"stockId":"no","date":"2026/1/5","type":"buy","shares":"1e400","price":-1}`, "股數必須為正數", "股數必須為正數"},
		{`{"stockId":"no","date":"2026/1/5","type":"buy","shares":1.5,"price":"x","fee":-1}`, "價格必須為正數", "價格必須為正數"},
		{`{"stockId":"no","date":"2026/1/5","type":"buy","shares":1.5,"price":1,"fee":-1,"tax":"x"}`, "手續費不可為負或非數字", "手續費不可為負或非數字"},
		{`{"stockId":"no","date":"2026/1/5","type":"buy","shares":1.5,"price":1,"tax":"x","accountId":"no"}`, "稅費不可為負或非數字", "稅費不可為負或非數字"},
		{`{"stockId":"no","date":"2026/1/5","type":"buy","shares":1.5,"price":1,"accountId":"theirs"}`, "股票不存在", "帳戶不存在或無權限"},
		{`{"stockId":"foreign","date":"2026/1/5","type":"sell","shares":1.5,"price":1}`, "股票不存在", "此修改會造成 2026-01-05 持有量為負 (預期 -1.5 股)"},
		{`{"stockId":"tw","date":"2026/1/5","type":"buy","shares":1.5,"price":1,"accountId":"theirs"}`, "股數必須為整數", "帳戶不存在或無權限"},
		{`{"stockId":"tw","date":"2026/1/5","type":"buy","shares":1,"price":1,"accountId":{}}`, "帳戶不存在或無權限", "帳戶不存在或無權限"},
	} {
		expect(t, send(t, h, "POST", trades, c.body), 400, c.post)
		expect(t, send(t, h, "PUT", trades+"/mine", c.body), 400, c.put)
	}
	for _, id := range []string{"hidden", "missing"} {
		expect(t, send(t, h, "PUT", trades+"/"+id, body("tw", "buy", day, 1, "")), 404, "交易紀錄不存在")
		if w := send(t, h, "DELETE", trades+"/"+id, ""); w.Code != 200 || w.Body.String() != `{"ok":true}` {
			t.Errorf("刪除不存在的交易得到 %d %s", w.Code, w.Body)
		}
	}
	for _, body := range []string{`{}`, `{"ids":[]}`, `{"ids":"mine"}`, `{"ids":{"0":"mine"}}`} {
		expect(t, send(t, h, "POST", trades+"/batch-delete", body), 400, "請選擇要刪除的紀錄")
	}
	for _, q := range [][2]string{{"GET", trades}, {"POST", trades}, {"PUT", trades + "/mine"}, {"DELETE", trades + "/mine"}, {"POST", trades + "/batch-delete"}, {"GET", "/api/stock-realized"}, {"GET", "/api/stock-realized-pl"}} {
		expect(t, h.Do("", q[0], q[1], "{}"), 401, "未登入")
	}
	if n := testdb.One[int](t, s, "SELECT count(*) FROM stock_transactions"); n != 2 {
		t.Errorf("拒絕的請求不可留下資料，現在有 %d 筆", n)
	}
}

// 新增時每一欄都明確寫入，不靠資料表的預設值。
func TestCreateFillsEveryColumn(t *testing.T) {
	s := testdb.New(t)
	h := ledgerWith(t, s)
	columns := `SELECT string_agg(quote_ident(column_name), ', ') FROM information_schema.columns
		WHERE table_schema = 'public' AND table_name = 'stock_transactions' AND column_default IS NOT NULL`
	for _, name := range strings.Split(testdb.One[string](t, s, columns), ", ") {
		testdb.Exec(t, s, "ALTER TABLE stock_transactions ALTER "+name+" DROP DEFAULT, ALTER "+name+" SET NOT NULL")
	}
	created(t, send(t, h, "POST", trades, body("tw", "buy", day, 1, `,"fee":0`)))
}

// 對應 tests/lib/stockHelpers.test.ts：日期篩選不影響先進先出的成本，今年的損益另外加總。
func TestRealizedFiltersAndYear(t *testing.T) {
	s := testdb.New(t)
	ledgerWith(t, s)
	addTrades(t, s, "u",
		row{id: "b1", stock: "tw", date: "2025-01-02", kind: "buy", shares: 100, price: 10},
		row{id: "b2", stock: "tw", date: "2025-01-03", kind: "buy", shares: 100, price: 20},
		row{id: "s1", stock: "tw", date: "2025-06-01", kind: "sell", shares: 100, price: 15},
		row{id: "s2", stock: "tw", date: "2026-02-01", kind: "sell", shares: 50, price: 25},
		row{id: "f1", stock: "us", date: "2025-01-02", kind: "buy", shares: 1, price: 10},
		row{id: "f2", stock: "us", date: "2026-01-02", kind: "sell", shares: 1, price: 12.345})
	load := func(o RealizedOptions) RealizedReport {
		t.Helper()
		var got RealizedReport
		err := s.InTx(t.Context(), func(tx pgx.Tx) (err error) {
			got, err = LoadRealized(t.Context(), tx, time.Date(2026, 7, 1, 0, 0, 0, 0, time.Local), "u", o)
			return err
		})
		if err != nil {
			t.Fatal(err)
		}
		return got
	}
	all := load(RealizedOptions{})
	if all.Summary.Count != 3 || all.Entries[0].TransactionID != "s2" || all.Summary.TotalRealizedPL != 752.35 || all.Summary.YTDRealizedPL != 252.35 ||
		all.Summary.TotalRealizedPLTWD != 824 || *all.Summary.OverallReturnRate != 37.43 {
		t.Errorf("得到 %+v %v", all, *all.Summary.OverallReturnRate)
	}
	if got := load(RealizedOptions{DateFrom: "2026-01-01", StockID: "tw"}); got.Summary.Count != 1 || got.Entries[0].CostPrice != 20 || got.Entries[0].RealizedPL != 250 {
		t.Errorf("得到 %+v", got)
	}
	if got := load(RealizedOptions{DateTo: "2025-12-31"}); got.Summary.Count != 1 || got.Entries[0].TransactionID != "s1" || got.Summary.YTDRealizedPL != 0 {
		t.Errorf("得到 %+v", got)
	}
	if got := load(RealizedOptions{StockID: "foreign"}); got.Entries == nil || got.Summary.Count != 0 || got.Summary.OverallReturnRate != nil {
		t.Errorf("得到 %+v", got)
	}
}
