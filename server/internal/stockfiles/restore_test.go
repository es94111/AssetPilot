package stockfiles

import (
	"fmt"
	"runtime"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/stocks"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func importFile(t testing.TB, h *testapi.API, user, path string, cells [][]string) importBody {
	t.Helper()
	return testapi.Read[importBody](t, h.Do(user, "POST", path+"/import", rowsBody(t, toRows(cells)...)), 200)
}

func exportCSV(t testing.TB, h *testapi.API, user, path string) [][]string {
	t.Helper()
	w := h.Do(user, "GET", path+"/export", "")
	if w.Code != 200 {
		t.Fatalf("%s 得到 %d %s", path, w.Code, w.Body)
	}
	return table(t, w.Header().Get("Content-Type"), w.Body.Bytes())
}

// 把資料匯出，再匯入另一個空的資料庫，持股、每一筆賣出的成本與損益都要相同。兩份檔案的先後不影響結果。
func TestRestore(t *testing.T) {
	t.Parallel()
	from := testdb.New(t)
	h := newAPI(t, from)
	seed(t, from, "u")
	send := func(path, body string) {
		t.Helper()
		if w := h.Do("u", "POST", path, body); w.Code != 201 {
			t.Fatalf("%s 得到 %d %s", body, w.Code, w.Body)
		}
	}
	send(tradesPath, `{"stockId":"u-tw","type":"buy","date":"2026-01-05","shares":100,"price":500,"accountId":"u-sec","note":"第一筆"}`)
	// 同一天有配股、再投資與一般買進，成本由先後決定。
	send(dividendsPath, `{"stockId":"u-tw","date":"2026-02-02","cashDividend":1000,"stockDividendShares":10,"accountId":"u-bank","note":"兩種","reinvest":true,"reinvestShares":2,"reinvestPrice":480.5}`)
	send(tradesPath, `{"stockId":"u-tw","type":"buy","date":"2026-02-02","shares":7,"price":300,"accountId":"u-sec"}`)
	send(dividendsPath, `{"stockId":"u-tw","date":"2026-02-02","stockDividendShares":3,"accountId":"u-sec"}`)
	send(tradesPath, `{"stockId":"u-tw","type":"sell","date":"2026-03-03","shares":105,"price":610,"accountId":"u-sec"}`)
	send(tradesPath, `{"stockId":"u-tw","type":"sell","date":"2026-03-04","shares":12,"price":620,"accountId":"u-sec"}`)
	send(tradesPath, `{"stockId":"u-us","type":"buy","date":"2026-02-02","shares":1.25,"price":200.125,"accountId":"u-sec"}`)
	send(dividendsPath, `{"stockId":"u-us","date":"2026-02-03","cashDividend":50,"accountId":"u-bank","reinvest":true,"reinvestShares":0.2,"reinvestPrice":210}`)
	send(tradesPath, `{"stockId":"u-us","type":"sell","date":"2026-03-04","shares":1.3,"price":250,"accountId":"u-sec"}`)

	files := map[string][][]string{tradesPath: exportCSV(t, h, "u", tradesPath), dividendsPath: exportCSV(t, h, "u", dividendsPath)}
	summary := func(s *store.Store) string {
		t.Helper()
		realized, err := stocks.LoadRealized(t.Context(), s.Pool, testapi.Start, "u", stocks.RealizedOptions{})
		if err != nil {
			t.Fatal(err)
		}
		var out []string
		for _, e := range realized.Entries {
			out = append(out, fmt.Sprintf("%s %s %v 成本 %v 損益 %v", e.SellDate, e.Symbol, e.Shares, e.TotalCost, e.RealizedPL))
		}
		return strings.Join(append(out, testdb.One[string](t, s, `SELECT string_agg(concat_ws(' ', symbol, held), ' ' ORDER BY symbol) FROM
			(SELECT s.symbol, trim_scale(sum(CASE WHEN type = 'buy' THEN t.shares ELSE -t.shares END)) AS held FROM stock_transactions t JOIN stocks s ON s.id = t.stock_id GROUP BY 1) x`)), "\n")
	}
	want := summary(from)
	if !strings.Contains(want, "2330 5") || strings.Count(want, "成本") != 3 {
		t.Fatalf("測試資料不對：%s", want)
	}
	for _, order := range [][]string{{tradesPath, dividendsPath}, {dividendsPath, tradesPath}} {
		to := testdb.New(t)
		h := newAPI(t, to)
		seed(t, to, "u")
		for _, path := range order {
			if got := importFile(t, h, "u", path, files[path]); got.Imported != len(files[path])-1 || got.Skipped != 0 {
				t.Fatalf("匯入 %s 得到 %+v", path, got)
			}
		}
		if got := summary(to); got != want {
			t.Errorf("先匯入 %s，還原後不同\n得到\n%s\n應為\n%s", order[0], got, want)
		}
		for path, file := range files {
			got := exportCSV(t, h, "u", path)
			slices.SortFunc(got, slices.Compare) // 股利的建立時間不在檔案裡，同一天的先後會變
			expected := slices.SortedFunc(slices.Values(file), slices.Compare)
			if !slices.EqualFunc(got, expected, slices.Equal[[]string]) {
				t.Errorf("再匯出的 %s 不同\n得到 %q\n應為 %q", path, got, expected)
			}
			if again := importFile(t, h, "u", path, file); again.Imported != 0 || again.Skipped != len(file)-1 || len(again.Errors) != 0 {
				t.Errorf("再匯入一次 %s 得到 %+v", path, again)
			}
		}
	}
}

// 同一檔股票放在兩家券商，同一天領到一樣多的現金股利、又各配了股：匯出再匯入，筆數、金額與帳戶都要相同。
func TestSameDividendInTwoAccounts(t *testing.T) {
	t.Parallel()
	const saved = `SELECT string_agg(concat_ws(' ', d.date, trim_scale(d.cash_dividend), trim_scale(d.stock_dividend_shares), a.name), ', ' ORDER BY d.date, a.name)
		FROM stock_dividends d LEFT JOIN accounts a ON a.id = d.account_id`
	second := func(s *store.Store) {
		testdb.Exec(t, s, `INSERT INTO accounts (id, user_id, name, category, account_type) VALUES ('u-sec2', 'u', '富邦', 'securities', '證券帳戶')`)
	}
	from := testdb.New(t)
	h := newAPI(t, from)
	seed(t, from, "u")
	second(from)
	for _, body := range []string{
		`{"stockId":"u-tw","date":"2026-02-02","cashDividend":1000,"accountId":"u-sec"}`, `{"stockId":"u-tw","date":"2026-02-02","cashDividend":1000,"accountId":"u-sec2"}`,
		`{"stockId":"u-tw","date":"2026-03-02","stockDividendShares":7,"accountId":"u-sec"}`, `{"stockId":"u-tw","date":"2026-03-02","stockDividendShares":7,"accountId":"u-sec2"}`,
	} {
		if w := h.Do("u", "POST", dividendsPath, body); w.Code != 201 {
			t.Fatal(w.Code, w.Body)
		}
	}
	want := testdb.One[string](t, from, saved)
	file := exportCSV(t, h, "u", dividendsPath)

	// 帳上已經有其中一筆時只補少的，不論是哪一家券商的。再匯入一次都略過。
	for n := range file[1:] {
		to := testdb.New(t)
		h := newAPI(t, to)
		seed(t, to, "u")
		second(to)
		if got := importFile(t, h, "u", dividendsPath, [][]string{file[0], file[n+1]}); got.Imported != 1 {
			t.Fatalf("先匯入第 %d 筆得到 %+v", n+1, got)
		}
		for _, c := range [][2]int{{3, 1}, {0, 4}} {
			if got := importFile(t, h, "u", dividendsPath, file); got.Imported != c[0] || got.Skipped != c[1] || len(got.Errors) != 0 {
				t.Errorf("得到 %+v，應新增 %d、略過 %d", got, c[0], c[1])
			}
		}
		if got := testdb.One[string](t, to, saved); got != want {
			t.Errorf("先有第 %d 筆，還原後不同\n得到 %s\n應為 %s", n+1, got, want)
		}
		// 帳戶寫得不一樣的仍然算同一筆，例如自動同步的股利記在別的帳戶，不能再入帳一次。
		moved := slices.Clone(file[1])
		moved[slices.Index(file[0], "帳戶")] = "銀行"
		if got := importFile(t, h, "u", dividendsPath, [][]string{file[0], moved}); got.Imported != 0 || got.Skipped != 1 {
			t.Errorf("換了帳戶得到 %+v", got)
		}
	}
}

// 第二批才失敗時，已經寫入的第一批和自動建立的股票也要還原，之後可以重新匯入。
func TestFailureLeavesNothing(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	h := newAPI(t, s)
	seed(t, s, "u")
	testdb.Exec(t, s, `CREATE FUNCTION refuse() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'row refused'; END $$`)
	for _, table := range []string{"stock_transactions", "stock_dividends"} {
		testdb.Exec(t, s, `CREATE TRIGGER refuse AFTER INSERT ON `+table+` FOR EACH ROW WHEN (NEW.note LIKE '%壞') EXECUTE FUNCTION refuse()`)
	}
	for path, row := range map[string]func(i int) object{
		tradesPath: func(i int) object { return sellRow(i+1, object{"symbol": "9999"}) },
		dividendsPath: func(i int) object {
			return object{"date": "2026-05-04", "symbol": "9998", "stockDividend": i + 1, "accountName": "元大"}
		},
	} {
		rows := make([]any, batchSize+5)
		for i := range rows {
			rows[i] = row(i)
		}
		rows[len(rows)-1].(object)["note"] = "壞"
		h.Want("u", "POST", path+"/import", rowsBody(t, rows...), 500,
			`{"error":"匯入失敗","message":"row refused","failedAt":"writing"}`)
		if got := testdb.One[string](t, s, `SELECT concat_ws(' ', (SELECT count(*) FROM stocks WHERE user_id = 'u'), (SELECT count(*) FROM stock_transactions), (SELECT count(*) FROM stock_dividends))`); got != "2 0 0" {
			t.Errorf("失敗後留下資料：%s", got)
		}
		h.Want("u", "POST", path+"/import", rowsBody(t, rows[0]), 200, `{"imported":1,"skipped":0,"errors":[],"warnings":[]}`)
		testdb.Exec(t, s, `DELETE FROM stocks WHERE symbol IN ('9998', '9999')`)
	}
}

// 損壞的檔案可能含空字元。說明是哪一列，不帶出資料庫的英文訊息，也不寫入任何資料。
func TestNulCharacter(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	h := newAPI(t, s)
	seed(t, s, "u")
	for path, row := range map[string]string{
		tradesPath:    `{"date":"2026-03-02","type":"buy","symbol":"7777","shares":1,"price":1,"note":"a\u0000b"}`,
		dividendsPath: `{"date":"2026-03-02","symbol":"7777","cashDividend":1,"accountName":"元大","note":"a\u0000b"}`,
	} {
		h.Want("u", "POST", path+"/import", `{"rows":[{},`+row+`]}`, 400, `{"error":"第 3 列含有空字元，檔案可能已經損壞。請用試算表重新另存成 CSV，再匯入一次"}`)
	}
	if n := testdb.One[int](t, s, "SELECT count(*) FROM stocks WHERE symbol = '7777'"); n != 0 {
		t.Error("留下了股票")
	}
}

// 從舊版升級的資料庫預設值可能不同，所以拿掉所有預設值後，寫入的內容仍要一樣。
func TestImportsIgnoreColumnDefaults(t *testing.T) {
	t.Parallel()
	var got [2]string
	for i := range got {
		s := testdb.New(t)
		h := newAPI(t, s)
		seed(t, s, "u")
		if i == 1 {
			for _, name := range []string{"stocks", "stock_transactions", "stock_dividends"} {
				testdb.Exec(t, s, testdb.One[string](t, s, `SELECT 'ALTER TABLE '||$1||' '||string_agg('ALTER COLUMN '||column_name||' DROP DEFAULT', ', ')
					FROM information_schema.columns WHERE table_schema = 'public' AND table_name = $1 AND column_default IS NOT NULL`, name))
			}
		}
		for path, row := range map[string]object{
			tradesPath: sellRow(50, object{"symbol": "9999"}),
			dividendsPath: {"date": "2026-05-04", "symbol": "9998", "cashDividend": 100, "stockDividend": 1, "accountName": "元大",
				"reinvest": "是", "reinvestShares": 1, "reinvestPrice": 50},
		} {
			h.Want("u", "POST", path+"/import", rowsBody(t, row), 200, `{"imported":1,"skipped":0,"errors":[],"warnings":[]}`)
		}
		// stocks.account_id 沒有人使用，舊結構也沒有這一欄，所以匯入時不寫入。
		got[i] = testdb.One[string](t, s, `SELECT string_agg(x, chr(10) ORDER BY x) FROM (
			SELECT (to_jsonb(s) - 'id' - 'updated_at' - 'account_id')::text AS x FROM stocks s UNION ALL SELECT (to_jsonb(t) - 'id' - 'stock_id' - 'created_at' - 'linked_dividend_id')::text FROM stock_transactions t
			UNION ALL SELECT (to_jsonb(d) - 'id' - 'stock_id' - 'created_at')::text FROM stock_dividends d) y`)
	}
	if got[0] != got[1] || strings.Count(got[0], "\n") != 7 {
		t.Errorf("得到\n%s\n應為\n%s", got[1], got[0])
	}
}

// 唯讀成員不能匯入，但可以匯出。共用帳本的資料歸帳本所有，不是操作的人。
// 配股沒有指定帳戶時，沿用最近一次買進的帳戶。同一天有好幾筆時是最後輸入的那一筆，和資料的實體順序無關。
func TestStockDividendUsesLastBuyAccount(t *testing.T) {
	t.Parallel()
	for name, order := range map[string][2]string{"先寫入較早的": {"early", "late"}, "先寫入較晚的": {"late", "early"}} {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			s := testdb.New(t)
			seed(t, s, "u")
			for _, id := range order {
				account, created := "u-sec", 1
				if id == "late" {
					account, created = "u-bank", 2
				}
				testdb.Exec(t, s, `INSERT INTO stock_transactions (id, user_id, stock_id, date, type, shares, price, account_id, created_at)
					VALUES ($1, 'u', 'u-tw', '2026-06-01', 'buy', 1000, 500, $2, $3)`, id, account, created)
			}
			w := newAPI(t, s).Do("u", "POST", dividendsPath+"/import", rowsBody(t, object{"date": "2026-07-01", "symbol": "2330", "cashDividend": 0, "股票股利": 5}))
			if w.Code != 200 || !strings.Contains(w.Body.String(), `"imported":1`) {
				t.Fatal(w.Code, w.Body)
			}
			if got := testdb.One[string](t, s, "SELECT account_id FROM stock_transactions WHERE date = '2026-07-01'"); got != "u-bank" {
				t.Errorf("用了 %s，應為最後輸入的 u-bank", got)
			}
		})
	}
}

func TestSharedLedger(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	h := newAPI(t, s)
	for _, user := range []string{"owner", "viewer"} {
		testdb.User(t, s, user)
	}
	testdb.Exec(t, s, `INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, timezone, is_shared, created_at) VALUES ('home', '家用', 'owner', 'data', 'Asia/Taipei', 1, 1)`)
	testdb.Exec(t, s, `INSERT INTO ledger_members (ledger_id, user_id, role) VALUES ('home', 'owner', 'owner'), ('home', 'viewer', 'viewer')`)
	for path, row := range map[string]object{tradesPath: sellRow(50, nil), dividendsPath: {"date": "2026-05-04", "symbol": "2330", "stockDividend": 1}} {
		for user, status := range map[string]int{"": 401, "viewer": 403, "owner": 200} {
			if w := h.Do(user, "POST", path+"/import", rowsBody(t, row), "X-Ledger-Id", "home"); w.Code != status {
				t.Errorf("%s %s 得到 %d %s", user, path, w.Code, w.Body)
			}
		}
		for user, status := range map[string]int{"": 401, "viewer": 200} {
			w := h.Do(user, "GET", path+"/export", "", "X-Ledger-Id", "home")
			if w.Code != status || status == 200 && !strings.Contains(w.Body.String(), "2026-05-04,TW,2330") {
				t.Errorf("%s 匯出 %s 得到 %d %s", user, path, w.Code, w.Body)
			}
		}
	}
	if n := testdb.One[int](t, s, `SELECT count(*) FROM stock_transactions WHERE user_id = 'data'`); n != 2 {
		t.Errorf("共用帳本有 %d 筆", n)
	}
}

// peak 執行 fn，回報耗時與記憶體最多增加多少。
func peak(b *testing.B, fn func()) {
	b.Helper()
	runtime.GC()
	var m runtime.MemStats
	runtime.ReadMemStats(&m)
	start, highest := m.HeapAlloc, m.HeapAlloc
	stop, done := make(chan struct{}), make(chan struct{})
	go func() {
		defer close(done)
		for {
			runtime.ReadMemStats(&m)
			highest = max(highest, m.HeapAlloc)
			select {
			case <-stop:
				return
			case <-time.After(5 * time.Millisecond):
			}
		}
	}()
	b.ResetTimer()
	fn()
	b.StopTimer()
	close(stop)
	<-done
	b.ReportMetric(float64(highest-start)/(1<<20), "MB-peak")
}

// 一萬列的匯入與匯出：
//
//	go test -run '^$' -bench . -benchtime 1x ./internal/stockfiles
func BenchmarkTenThousandRows(b *testing.B) {
	const n = 10000
	s := testdb.New(b)
	h := newAPI(b, s)
	seed(b, s, "u")
	trades, given := make([]any, n), make([]any, n)
	for i := range n {
		day := time.Date(2020, 1, 1, 0, 0, 0, 0, time.UTC).AddDate(0, 0, i/5).Format(time.DateOnly)
		kind := "buy"
		if i%4 == 3 {
			kind = "sell"
		}
		symbol := fmt.Sprint(1000 + i%50)
		trades[i] = object{"日期": day, "市場": "TW", "股票代號": symbol, "股票名稱": "合成" + symbol, "類型": kind, "股數": "1000", "成交價": fmt.Sprint(10 + i), "手續費": "20", "帳戶": "元大", "備註": "備註",
			"FIFO 排序時間": fmt.Sprint(1600000000000 + i), "FIFO 排序識別碼": knownID(i)}
		given[i] = object{"日期": day, "市場": "TW", "股票代號": symbol, "現金股利": fmt.Sprint(1000 + i), "股票股利": "10", "再投資": "是", "再投資股數": "1", "再投資價格": "50", "帳戶": "元大", "備註": "備註"}
	}
	run := func(name, method, path, body string) {
		b.Run(name, func(b *testing.B) {
			if b.N > 1 {
				b.Skip("第二次匯入都是重複資料，請加上 -benchtime 1x")
			}
			peak(b, func() {
				if w := h.Do("u", method, path, body); w.Code != 200 || method == "POST" && !strings.Contains(w.Body.String(), fmt.Sprintf(`"imported":%d,`, n)) {
					b.Fatalf("得到 %d %.300s", w.Code, w.Body)
				}
			})
		})
	}
	run("匯入交易", "POST", tradesPath+"/import", rowsBody(b, trades...))
	run("匯入股利", "POST", dividendsPath+"/import", rowsBody(b, given...))
	for _, format := range []string{"csv", "xlsx"} {
		run("匯出交易/"+format, "GET", tradesPath+"/export?format="+format, "")
		run("匯出股利/"+format, "GET", dividendsPath+"/export?format="+format, "")
	}
}
