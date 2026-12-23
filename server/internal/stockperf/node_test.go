package stockperf

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"hash/fnv"
	"io"
	"math"
	"math/rand/v2"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"slices"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/xuri/excelize/v2"

	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const route = "/api/stock-performance"

// market 是假的證交所、櫃買與 Yahoo。股價由代號與日期決定，兩邊查到的都相同。
//
// 9001 一律查詢失敗，0050 在 2026 年 11 月失敗，2027 年起沒有資料。代號以 7 結尾的每個月 10 日以後停牌，會出現超過 7 天沒有股價的日子。
// 0050 在 2026-06-10 一拆四。
type market struct {
	mu    sync.Mutex
	calls []string
	on    func() // 每次連線時執行
}

func price(symbol string, day time.Time) (float64, bool) {
	if day.Year() > 2026 || day.Weekday() == time.Saturday || day.Weekday() == time.Sunday || strings.HasSuffix(symbol, "7") && day.Day() > 10 {
		return 0, false
	}
	h := fnv.New32a()
	_, _ = h.Write([]byte(symbol))
	base := float64(h.Sum32()%400) + 20
	if symbol == "0050" && day.Before(time.Date(2026, 6, 10, 0, 0, 0, 0, time.UTC)) {
		base *= 4
	}
	return math.Round((base+10*math.Sin(float64(day.Unix()/86400)/9))*100) / 100, true
}

func reply(address string) (int, string) {
	u, _ := url.Parse(address)
	q := u.Query()
	object := func(v any) (int, string) { b, _ := json.Marshal(v); return 200, string(b) }
	switch {
	case q.Get("stockNo") == "9001" || q.Get("code") == "9001" || strings.HasSuffix(u.Path, "/FAIL"),
		q.Get("stockNo") == "0050" && q.Get("date") == "20261101", q.Get("code") == "0050" && q.Get("date") == "2026/11/01":
		return 500, ""
	case u.Host == "www.twse.com.tw":
		first, _ := time.Parse("20060102", q.Get("date"))
		rows := [][]string{}
		for day := first; day.Month() == first.Month(); day = day.AddDate(0, 0, 1) {
			if p, ok := price(q.Get("stockNo"), day); ok {
				text := strconv.FormatFloat(p, 'f', 2, 64)
				rows = append(rows, []string{fmt.Sprintf("%d/%s", day.Year()-1911, day.Format("01/02")), "1,000", "1,000", text, text, text, text})
			}
		}
		if len(rows) == 0 || strings.HasPrefix(q.Get("stockNo"), "6") {
			return object(map[string]any{"stat": "很抱歉，沒有符合條件的資料!"})
		}
		return object(map[string]any{"stat": "OK", "data": rows})
	case u.Host == "www.tpex.org.tw":
		return object(map[string]any{"stat": "ok", "tables": []any{map[string]any{"data": [][]string{{"115/01/05", "1", "1", "8", "8", "8", "8.5"}, {"115/03/31", "1", "1", "9", "9", "9", "9.25"}}}}})
	case u.Host == "query1.finance.yahoo.com":
		from, _ := strconv.ParseInt(q.Get("period1"), 10, 64)
		to, _ := strconv.ParseInt(q.Get("period2"), 10, 64)
		times, closes := []int64{}, []any{}
		for at := from; at <= to; at += 86400 {
			day := time.Unix(at, 0).UTC()
			if p, ok := price(u.Path, day); ok {
				times = append(times, at+52200)
				closes = append(closes, p)
				if day.Day() == 3 {
					closes[len(closes)-1] = nil
				}
			}
		}
		return object(map[string]any{"chart": map[string]any{"result": []any{map[string]any{"meta": map[string]any{"gmtoffset": -18000},
			"timestamp": times, "indicators": map[string]any{"quote": []any{map[string]any{"close": closes}}}}}}})
	}
	return 404, ""
}

func (m *market) RoundTrip(r *http.Request) (*http.Response, error) {
	m.mu.Lock()
	m.calls = append(m.calls, r.URL.String())
	m.mu.Unlock()
	if m.on != nil {
		m.on()
	}
	status, body := reply(r.URL.String())
	return &http.Response{StatusCode: status, Header: http.Header{}, Body: io.NopCloser(strings.NewReader(body))}, nil
}

func newAPI(t testing.TB, s *store.Store, m *market) *testapi.API {
	return testapi.New(t, s, func(rt *httpapi.Router, d *core.Deps) {
		d.HTTP = &http.Client{Transport: m}
		d.Audit = audit.New(audit.Options{Store: s, Env: d.Env, Now: d.Now, Log: d.Log})
		Register(rt, d)
	})
}

type nodeResponse struct {
	Status int    `json:"status"`
	Type   string `json:"type"`
	Name   string `json:"name"`
	Body   []byte `json:"body"`
}

type request struct{ user, query string }

// runNode 讓現行 Node 路由在另一個內容相同的測試庫執行同一批查詢。
func runNode(t *testing.T, s *store.Store, requests []request) (out []nodeResponse) {
	t.Helper()
	upstream := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		status, body := reply(r.URL.Query().Get("url"))
		w.WriteHeader(status)
		_, _ = w.Write([]byte(body))
	}))
	defer upstream.Close()
	list := make([]map[string]string, len(requests))
	for i, q := range requests {
		list[i] = map[string]string{"user": q.user, "method": "GET", "path": route + q.query}
	}
	in, err := json.Marshal(map[string]any{"now": testapi.Start.UnixMilli(), "market": upstream.URL, "requests": list})
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithTimeout(t.Context(), 6*time.Minute)
	defer cancel()
	cmd := exec.CommandContext(ctx, "node", "--experimental-transform-types", "--import", "./tests/setup/register.mjs", "server/testdata/stock-files.mjs")
	cmd.Dir = "../../.." // Node 從目前目錄尋找 lib/pgSyncWorker.cjs，找不到時會一直等待
	cmd.Env = []string{
		"PATH=" + os.Getenv("PATH"), "NODE_ENV=test", "TZ=UTC", "DATABASE_URL=" + s.Pool.Config().ConnString(),
		"ENV_PATH=" + filepath.Join(t.TempDir(), ".env"), "JWT_SECRET=synthetic-only", "API_TOKEN_ENCRYPTION_KEY=synthetic-only",
		"ASSETPILOT_GO_JOBS=recurring,stock-recurring,stock-price",
	}
	var stderr bytes.Buffer
	cmd.Stdin, cmd.Stderr = bytes.NewReader(in), &stderr
	b, err := cmd.Output()
	if err != nil {
		t.Fatalf("Node 執行失敗：%v\n%s", err, stderr.String())
	}
	lines := bytes.Split(bytes.TrimSpace(b), []byte("\n"))
	if err := json.Unmarshal(lines[len(lines)-1], &out); err != nil || len(out) != len(requests) {
		t.Fatalf("Node 的輸出不完整：%v，%d 筆", err, len(out))
	}
	return out
}

func pick[T any](r *rand.Rand, list ...T) T { return list[r.IntN(len(list))] }

const portfolios = 14

// seedRandom 用固定的亂數種子建立投資組合，兩個資料庫的內容會完全相同。
func seedRandom(t *testing.T, s *store.Store, r *rand.Rand) {
	t.Helper()
	for i := range portfolios {
		user := fmt.Sprintf("p%d", i)
		testdb.User(t, s, user)
		if i%3 > 0 {
			testdb.Exec(t, s, `INSERT INTO exchange_rates (user_id, currency, rate_to_twd, updated_at, is_manual) VALUES ($1, 'USD', $2, 1782000000000, $3), ($1, 'JPY', '0.2145', 1700000000000, 1)`,
				user, pick(r, "31.2345", "32"), i%2)
		}
		if i == 0 {
			continue // 沒有任何股票
		}
		symbols := []string{"2330", "0050", "2317", "6488", "1101"}
		if i == 1 {
			symbols = []string{"2330", "9001"}
		}
		for k, symbol := range append(symbols, "AAPL", "BRK.B", "FAIL") {
			market, stock := "TW", fmt.Sprintf("%s-%d", user, k)
			if k >= len(symbols) {
				market = pick(r, "US", "us")
			}
			if symbol == "FAIL" && i > 3 {
				continue
			}
			testdb.Exec(t, s, `INSERT INTO stocks (id, user_id, symbol, name, market) VALUES ($1, $2, $3, $3, $4)`, stock, user, symbol, market)
			for n := range r.IntN(9) {
				id := fmt.Sprintf("%s-t%d", stock, n)
				day := time.Date(2025, 12, 1, 0, 0, 0, 0, time.UTC).AddDate(0, 0, r.IntN(150)).Format(time.DateOnly)
				kind, note, linked, unit := pick(r, "buy", "buy", "sell"), pick[any](r, "", nil, "備註"), "", pick[any](r, 10.5, 99.99, 500, 1234.5678)
				if kind == "buy" && r.IntN(4) == 0 {
					note, linked, unit = pick[any](r, "[SYNTH] 股票股利配發", " [DRIP] 股利再投資", "其他"), pick(r, "", "d"), pick[any](r, 0, 20)
				}
				testdb.Exec(t, s, `INSERT INTO stock_transactions (id, user_id, stock_id, date, type, shares, price, fee, tax, note, linked_dividend_id, created_at) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12)`,
					id, user, stock, day, kind, pick[any](r, 1, 10, 100, 0.125, 1000), unit, pick[any](r, 0, 20, 1.425, nil, 5000), pick[any](r, 0, 3, nil), note, linked, n)
			}
			for n := range r.IntN(4) {
				day := time.Date(2025, 12, 20, 0, 0, 0, 0, time.UTC).AddDate(0, 0, r.IntN(120)).Format(time.DateOnly)
				testdb.Exec(t, s, `INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend, amount, reinvest, reinvest_shares, reinvest_price, stock_dividend_shares) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)`,
					fmt.Sprintf("%s-d%d", stock, n), user, stock, day, pick[any](r, 0, 100, 55.555, nil), pick[any](r, 0, 7.5), pick[any](r, 0, 1, nil), pick[any](r, 0, 1.5, nil), pick[any](r, 0, 20.25, nil), pick[any](r, nil, 0, 1, 10, 61.7))
			}
		}
	}
}

func requests(r *rand.Rand) []request {
	out := []request{
		{"p2", "?format=pdf"}, {"p2", "?format=pdf&baseCurrency=xx"}, {"p2", "?baseCurrency=xx&from=bad"}, {"p2", "?baseCurrency=%20&from=2026-01-05&to=2026-01-05"},
		{"p2", "?from=bad"}, {"p2", "?from=2026-02-31"}, {"p2", "?to=2026-1-5"}, {"p2", "?from=2026-02-02&to=2026-02-01"}, {"p2", "?from=2023-01-01&to=2026-01-02"},
		{"p2", "?from=2023-01-01&to=2026-01-01&market=US"}, {"p2", ""}, {"p2", "?market=us&format=CSV"}, {"p2", "?from=&to=&market=&format=XLSX&baseCurrency="},
		{"p0", "?from=2026-01-05&to=2026-03-31"}, {"p0", "?from=2026-01-05&to=2026-03-31&format=csv&market=US&baseCurrency=JPY"},
		{"p1", "?from=2026-02-10&to=2026-02-20"}, {"p1", "?from=2026-02-10&to=2026-02-20&format=csv"}, {"p3", "?from=2026-02-10&to=2026-02-20&market=US"},
		{"p4", "?from=2026-02-10&to=2026-02-20&baseCurrency=XAF"}, {"p4", "?from=2027-01-01&to=2027-02-01"},
		{"p4", "?from=2027-03-01&to=2027-03-05"}, {"p4", "?from=2027-03-01&to=2027-03-05&format=csv"}, {"p4", "?from=2026-11-10&to=2026-11-12"}, {"p4", "?from=2026-11-10&to=2026-11-12&format=xlsx"},
	}
	for n := range 90 {
		from := time.Date(2025, 12, 25, 0, 0, 0, 0, time.UTC).AddDate(0, 0, r.IntN(90))
		to := from.AddDate(0, 0, pick(r, 0, 1, 20, 60, 100))
		out = append(out, request{fmt.Sprintf("p%d", 4+n%(portfolios-4)), fmt.Sprintf("?market=%s&from=%s&to=%s&format=%s&baseCurrency=%s", pick(r, "TW", "US"),
			from.Format(time.DateOnly), to.Format(time.DateOnly), pick(r, "json", "json", "csv", "xlsx"), pick(r, "", "twd", "USD", "JPY", "EUR", "XAF"))})
	}
	return out
}

// sheet 列出每個有內容的儲存格：位置、型別、內容與數字格式。
func sheet(t *testing.T, content []byte) (out []string) {
	t.Helper()
	book, err := excelize.OpenReader(bytes.NewReader(content))
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = book.Close() }()
	rows, err := book.GetRows("Data", excelize.Options{RawCellValue: true})
	if err != nil {
		t.Fatal(err)
	}
	for r, row := range rows {
		for c, value := range row {
			at, _ := excelize.CoordinatesToCellName(c+1, r+1)
			kind, _ := book.GetCellType("Data", at)
			id, _ := book.GetCellStyle("Data", at)
			style, err := book.GetStyle(id)
			if err != nil {
				t.Fatal(err)
			}
			format := ""
			if style.CustomNumFmt != nil {
				format = *style.CustomNumFmt
			}
			text := kind == excelize.CellTypeInlineString || kind == excelize.CellTypeSharedString
			if n, err := strconv.ParseFloat(value, 64); err == nil && !text {
				value = fmt.Sprint(n)
			}
			if value != "" {
				out = append(out, fmt.Sprintf("%s 文字=%v %s %s", at, text, value, format))
			}
		}
	}
	return out
}

func audits(t *testing.T, s *store.Store) []string {
	t.Helper()
	rows, err := s.Pool.Query(t.Context(), `SELECT concat_ws(' ', user_id, role, action, result, is_admin_operation, metadata) FROM data_operation_audit_log ORDER BY 1`)
	if err != nil {
		t.Fatal(err)
	}
	list, err := pgx.CollectRows(rows, pgx.RowTo[string])
	if err != nil {
		t.Fatal(err)
	}
	return list
}

// 同一批查詢，Go 與 Node 各在自己的資料庫執行，JSON、CSV 的每個位元組、Excel 的每一格與稽核都要相同。
func TestPerformanceMatchesNode(t *testing.T) {
	t.Parallel()
	const seed = 20261224
	goDB, nodeDB := testdb.New(t), testdb.New(t)
	seedRandom(t, goDB, rand.New(rand.NewPCG(seed, 1)))
	seedRandom(t, nodeDB, rand.New(rand.NewPCG(seed, 1)))
	list := requests(rand.New(rand.NewPCG(seed, 2)))
	want := runNode(t, nodeDB, list)
	h := newAPI(t, goDB, &market{})
	seen := map[string]int{}
	for i, q := range list {
		w := h.Do(q.user, "GET", route+q.query, "")
		kind := w.Header().Get("Content-Type")
		if w.Code != want[i].Status || w.Header().Get("Content-Disposition") != want[i].Name {
			t.Fatalf("%v\n得到 %d %q %.500s\n應為 %d %q %.500s", q, w.Code, w.Header().Get("Content-Disposition"), w.Body, want[i].Status, want[i].Name, want[i].Body)
		}
		switch {
		case strings.HasPrefix(kind, "text/csv"):
			seen["csv"]++
			if w.Body.String() != string(want[i].Body) {
				t.Fatalf("%v\n得到\n%s\n應為\n%s", q, w.Body, want[i].Body)
			}
		case strings.Contains(kind, "spreadsheet"):
			seen["xlsx"]++
			if got, expected := sheet(t, w.Body.Bytes()), sheet(t, want[i].Body); !slices.Equal(got, expected) {
				t.Fatalf("%v\n得到\n%s\n應為\n%s", q, strings.Join(got, "\n"), strings.Join(expected, "\n"))
			}
		default:
			var got, expected map[string]any
			if err := json.Unmarshal(w.Body.Bytes(), &got); err != nil {
				t.Fatal(err)
			}
			if err := json.Unmarshal(want[i].Body, &expected); err != nil {
				t.Fatal(err)
			}
			if !reflect.DeepEqual(got, expected) {
				for key := range expected {
					if !reflect.DeepEqual(got[key], expected[key]) {
						a, _ := json.Marshal(got[key])
						b, _ := json.Marshal(expected[key])
						t.Errorf("%v 的 %s\n得到 %s\n應為 %s", q, key, a, b)
					}
				}
				t.FailNow()
			}
			if w.Code == 200 {
				for _, part := range []string{"xirr", "twr", "benchmark", "fx"} {
					v := got[part].(map[string]any)
					seen[fmt.Sprint(part, " ", v["status"], v["available"], " ", v["reason"])]++
				}
				if len(got["missingPrices"].([]any)) > 0 {
					seen["缺價"]++
				}
			}
		}
	}
	for key, n := range seen {
		t.Logf("%4d %s", n, key)
	}
	for _, key := range []string{"csv", "xlsx", "缺價", "xirr ok<nil> <nil>", "xirr unavailable<nil> missing-valuation", "twr ok<nil> <nil>", "twr incomplete<nil> <nil>",
		"benchmark <nil> true <nil>", "benchmark <nil> false fetch-failed", "benchmark <nil> false no-data", "benchmark <nil> false missing-price", "fx ok<nil> <nil>", "fx identity<nil> <nil>", "fx unavailable<nil> <nil>"} {
		if seen[key] == 0 {
			t.Errorf("沒有比對到「%s」", key)
		}
	}
	if got, expected := audits(t, goDB), audits(t, nodeDB); !slices.Equal(got, expected) || len(got) < 20 {
		t.Errorf("稽核不同\n得到 %s\n應為 %s", strings.Join(got, "\n"), strings.Join(expected, "\n"))
	}
}

// 查歷史股價可能要好幾秒，期間不能占用資料庫連線。連線池只有一條時，報價途中仍要查得到資料庫。
func TestNoConnectionHeldWhileFetching(t *testing.T) {
	t.Parallel()
	s := testdb.NewSize(t, 1)
	testdb.User(t, s, "u")
	testdb.Exec(t, s, `INSERT INTO stocks (id, user_id, symbol, name, market) VALUES ('s', 'u', '2330', '', 'TW')`)
	m := &market{on: func() {
		ctx, cancel := context.WithTimeout(t.Context(), 5*time.Second)
		defer cancel()
		if _, err := s.Pool.Exec(ctx, "SELECT 1"); err != nil {
			t.Error("查股價時占用了資料庫連線：", err)
		}
	}}
	h := newAPI(t, s, m)
	if w := h.Do("u", "GET", route+"?from=2026-02-10&to=2026-02-11", ""); w.Code != 200 || len(m.calls) != 2 {
		t.Errorf("得到 %d %s，連線 %d 次", w.Code, w.Body, len(m.calls))
	}
	if w := h.Do("", "GET", route, ""); w.Code != 401 {
		t.Errorf("沒有登入時得到 %d", w.Code)
	}
}
