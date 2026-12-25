package stockapi

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"math/rand/v2"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/noderef"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

type nodeRequest struct {
	Method string `json:"method"`
	Path   string `json:"path"`
	Body   string `json:"body"`
}

type nodeResponse struct {
	Status int    `json:"status"`
	Text   string `json:"text"`
	ID     any    `json:"id"`
}

// runNode 讓現行 Node 路由在另一個內容相同的測試庫執行同一批請求，時間與行情由呼叫端決定。
func runNode(t *testing.T, s *store.Store, now time.Time, answer func(address string) (int, string), requests []nodeRequest) (out []nodeResponse) {
	t.Helper()
	market := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		status, body := answer(r.URL.Query().Get("url"))
		w.WriteHeader(status)
		_, _ = w.Write([]byte(body))
	}))
	defer market.Close()
	in, err := json.Marshal(map[string]any{"user": "u", "now": now.UnixMilli(), "market": market.URL, "requests": requests})
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithTimeout(t.Context(), 2*time.Minute)
	defer cancel()
	cmd := noderef.Command(t, ctx, "stock-core.mjs")
	cmd.Env = []string{
		"PATH=" + os.Getenv("PATH"), "NODE_ENV=test", "TZ=UTC", "DATABASE_URL=" + s.Pool.Config().ConnString(),
		"ENV_PATH=" + filepath.Join(t.TempDir(), ".env"), "JWT_SECRET=synthetic-only", "API_TOKEN_ENCRYPTION_KEY=synthetic-only",
		"ASSETPILOT_GO_JOBS=recurring,stock-recurring,stock-price", // 自動工作會打亂順序，由這裡的請求明確觸發
	}
	var stderr bytes.Buffer
	cmd.Stdin, cmd.Stderr = bytes.NewReader(in), &stderr
	b, err := cmd.Output()
	if err != nil {
		t.Fatalf("Node 執行失敗：%v\n%s", err, stderr.String())
	}
	lines := bytes.Split(bytes.TrimSpace(b), []byte("\n"))
	if err := json.Unmarshal(lines[len(lines)-1], &out); err != nil {
		t.Fatal(err)
	}
	return out
}

func pick[T any](r *rand.Rand, list ...T) T { return list[r.IntN(len(list))] }

const nodeStocks = 24

func stockID(i int) string { return fmt.Sprintf("s%02d", i) }

// seedRandom 用固定的亂數種子建立資料，兩個資料庫的內容會完全相同。
//
// 賣出都在計畫開始之前。同一次處理入帳的買進建立時間相同，只能用隨機的識別碼分先後，
// 若之後還有賣出，兩邊的先進先出成本就會不同。
func seedRandom(t *testing.T, s *store.Store, r *rand.Rand) {
	testdb.User(t, s, "u")
	testdb.User(t, s, "other")
	for _, id := range []string{"sec", "bank"} {
		addAccount(t, s, "u", id)
	}
	addAccount(t, s, "other", "theirs")
	addStock(t, s, "other", "foreign", "TW", 5)
	addPlan(t, s, "other", "theirplan", "foreign", "daily", "2026-12-01", 1000, "")
	testdb.Exec(t, s, `INSERT INTO exchange_rates (user_id, currency, rate_to_twd, updated_at, is_manual) VALUES ('u', 'USD', '31.1234', 1, 1)`)
	// 舊版升級上來的資料庫沒有這些限制，可能留著奇怪的資料。最後一個只檢查新的寫入，所以建好資料再加回去。
	positive := testdb.One[string](t, s, `SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conname = 'stock_transactions_values_nonnegative'`)
	testdb.Exec(t, s, `ALTER TABLE stock_transactions DROP CONSTRAINT IF EXISTS stock_transactions_type_check, DROP CONSTRAINT IF EXISTS stock_transactions_shares_check, DROP CONSTRAINT IF EXISTS stock_transactions_values_nonnegative`)
	n := 0
	for i := range nodeStocks {
		market := pick(r, "TW", "TW", "TW", "tw", "US", "us")
		testdb.Exec(t, s, `INSERT INTO stocks (id, user_id, symbol, name, market, currency, stock_type, current_price, delisted, updated_at) VALUES ($1, 'u', $2, '名稱' || $1, $3, $4, $5, $6, $7, $8::bigint)`,
			stockID(i), fmt.Sprintf("X%03d", i), market, pick[any](r, "TWD", "USD", "TWD"), pick[any](r, "stock", "stock", "stock", "etf", "warrant", nil, "other"),
			pick[any](r, 0, 0, nil, 9.99, 587, 1234.5678, 0.07), pick[any](r, 0, 0, 0, 1, nil), pick[any](r, 1, 1700000000000, nil))
		if i%8 == 7 {
			continue // 沒有交易也沒有股利，會被清理
		}
		for range r.IntN(4) {
			n++
			testdb.Exec(t, s, `INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend, stock_dividend_shares) VALUES ($1, 'u', $2, $3, $4, $5)`,
				fmt.Sprintf("d%03d", n), stockID(i), pick(r, "2025-07-15", "2026-07-15", "2026-01-31", "2026-08-02", "2026/9/1", "20261001"), pick[any](r, nil, 0, 12.5, 1000, 0.1), pick[any](r, nil, 0, 0, 1, 2.5))
		}
		for range r.IntN(9) {
			n++
			kind, price, note := pick(r, "buy", "buy", "buy", "sell", "sell"), pick(r, 9.99, 50, 587, 1234.5678), pick[any](r, "", nil, "備註")
			if kind == "buy" && r.IntN(4) == 0 {
				price, note = 0, pick[any](r, "[SYNTH] 股票股利配發", "股票股利配發", "舊的 [SYNTH] 股票股利", "[DRIP] 股利再投資")
			}
			shares := pick(r, 1, 2, 3, 0.3, 1000, 999)
			if kind == "buy" && r.IntN(8) == 0 {
				shares = 0
			}
			testdb.Exec(t, s, `INSERT INTO stock_transactions (id, user_id, stock_id, date, type, shares, price, fee, tax, note, tax_auto_calculated, created_at) VALUES ($1, 'u', $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)`,
				fmt.Sprintf("t%04d", n), stockID(i), pick(r, "2026-01-02", "2026-01-05", "2026-02-10"), pick(r, kind, kind, kind, kind, kind, kind, "split"), shares,
				price, pick[any](r, nil, 0, 20, 1.5, 0.07), pick[any](r, nil, 0, 3, 0.33), note, pick[any](r, nil, 0, 1, 1), pick[any](r, nil, 1, 1, 2))
		}
	}
	testdb.Exec(t, s, `ALTER TABLE stock_transactions ADD CONSTRAINT stock_transactions_values_nonnegative `+positive)
	for i := range 16 {
		addPlan(t, s, "u", fmt.Sprintf("p%02d", i), stockID(i), pick(r, "daily", "weekly", "monthly", "yearly"), pick(r, planDays...),
			pick(r, 3000, 100000, 50, 1234.56), pick(r, "", "sec", "bank", "gone"))
		testdb.Exec(t, s, `UPDATE stock_recurring SET note = $2, last_generated = $3, is_active = $4, updated_at = $5 WHERE id = $1`,
			fmt.Sprintf("p%02d", i), pick[any](r, "", nil, "每月"), pick[any](r, nil, nil, "", "2026-11-26", "2026-10-31", "bad"), pick(r, 1, 1, 1, 0), i+2)
	}
	testdb.Exec(t, s, `UPDATE stock_recurring SET created_at = updated_at`)
}

// 感恩節、週末、台股補假、今天，以及還沒到的日子。
var planDays = []string{"2025-12-25", "2026-10-31", "2026-11-26", "2026-11-27", "2026-12-19", "2026-12-23", "2026-12-24", "2027-01-01"}

func randomRequests(r *rand.Rand) (out []nodeRequest) {
	var newStocks, newPlans []string
	target := func(list []string, prefix string, n int) string {
		if len(list) > 0 && r.IntN(3) == 0 {
			return pick(r, list...)
		}
		if r.IntN(12) == 0 {
			return pick(r, "foreign", "theirplan", "missing")
		}
		return fmt.Sprintf("%s%02d", prefix, r.IntN(n))
	}
	strange := func() any {
		return pick[any](r, "", nil, 0, -1, "abc", " 5 ", 1.5, true, false, "20261205", "2026/12/5", "1e400", "0x10", "theirs", "US", " us ", []any{"US"}, []any{7}, "\ufeff")
	}
	send := func(method, path string, body map[string]any) {
		if len(body) > 0 && r.IntN(4) == 0 { // 換掉或拿掉一個欄位
			fields := make([]string, 0, len(body))
			for k := range body {
				fields = append(fields, k)
			}
			slices.Sort(fields)
			field := pick(r, fields...)
			body[field] = strange()
			if _, list := body[field].([]any); list && !slices.Contains([]string{"market", "symbol", "frequency", "stockType"}, field) {
				body[field] = 7 // 其他欄位的陣列由資料庫驅動程式轉換，寫法和 String() 不同
			}
			if r.IntN(4) == 0 {
				delete(body, field)
			}
		}
		b, _ := json.Marshal(body)
		text := string(b)
		if body == nil {
			text = pick(r, "", "bad", "[]", "null")
		}
		out = append(out, nodeRequest{method, path, text})
	}
	for i := range 320 {
		id := fmt.Sprintf("{{%d}}", len(out))
		switch n := r.IntN(22); {
		case n < 4:
			send("GET", pick(r, "/api/stocks", "/api/stock-recurring", "/api/stocks", "/api/stock-settings"), nil)
		case n < 7:
			market := pick(r, "TW", "US")
			send("POST", "/api/stocks", map[string]any{"market": market, "name": pick[any](r, "新股票", " 前後空白 ", "  ", 5),
				"symbol":    pick(r, fmt.Sprintf("N%d", i), fmt.Sprintf("n%d", i), fmt.Sprintf("00%d", i), fmt.Sprintf("B%d.C", i), fmt.Sprintf(" A %d", i), "X001", "x002", "太長的代號太長的", fmt.Sprintf("ABCDE%d", i)),
				"stockType": pick(r, "stock", "etf", "warrant", "", "ETF")})
			newStocks = append(newStocks, id)
		case n < 10:
			body := map[string]any{}
			if r.IntN(2) == 0 {
				body["name"] = pick(r, "改名", "", " 空白 ")
			}
			if r.IntN(2) == 0 {
				body["currentPrice"] = pick[any](r, 88, 0, "12.5", 0.1, 1e-7, 123456789.123, " 7 ", nil)
			}
			if r.IntN(2) == 0 {
				body["stockType"] = pick(r, "stock", "etf", "warrant", "bad")
			}
			send("PUT", "/api/stocks/"+target(newStocks, "s", nodeStocks), body)
		case n < 11 && i > 200: // 太早刪除，後面就沒有股票可以入帳
			send("DELETE", "/api/stocks/"+target(newStocks, "s", nodeStocks), nil)
		case n < 12 && i > 280:
			send("POST", "/api/stocks/cleanup", nil)
		case n < 13:
			send("PUT", "/api/stock-settings", map[string]any{"feeRate": pick[any](r, 0.001425, 0.001, "0.002", 0.03), "feeDiscount": pick[any](r, 0.28, 0.6, 1, 0), "feeMinLot": pick[any](r, 20, 1.5, -0.4),
				"sellTaxRateEtf": pick(r, 0.001, 0.002), "sellTaxMin": pick(r, 0, 1, 3)})
		case n < 17:
			body := map[string]any{"stockId": target(newStocks, "s", nodeStocks), "amount": pick[any](r, 3000, "5000", 0.5, 100000, 987.65), "frequency": pick(r, "daily", "weekly", "monthly", "yearly"),
				"startDate": pick(r, planDays...), "accountId": pick(r, "", "sec", "bank", "theirs"), "note": pick[any](r, "", "備註", 5, nil)}
			if r.IntN(2) == 0 {
				send("POST", "/api/stock-recurring", body)
				newPlans = append(newPlans, id)
			} else {
				send("PUT", "/api/stock-recurring/"+target(newPlans, "p", 16), body)
			}
		case n < 18:
			send("DELETE", "/api/stock-recurring/"+target(newPlans, "p", 16), nil)
		case n < 20:
			send("PATCH", "/api/stock-recurring/"+target(newPlans, "p", 16)+"/toggle", nil)
		default:
			send("POST", "/api/stock-recurring/process", nil)
		}
	}
	return out
}

var (
	newMillis = regexp.MustCompile(`"(created_at|updated_at|updatedAt|lastQuotedAt)": ?"?17979984\d{5}\b"?`) // 舊結構的 stocks.updated_at 是文字
	reference = regexp.MustCompile(`\{\{(\d+)\}\}`)
)

// 320 個依序送出的請求，Go 與 Node 各在自己的資料庫執行，回應的每個位元組（含欄位順序）與最後的資料都要相同。
func TestStocksMatchNode(t *testing.T) {
	for _, seed := range []uint64{20261223, 7} {
		t.Run(fmt.Sprint(seed), func(t *testing.T) { t.Parallel(); matchNode(t, seed) })
	}
}

var (
	dayFields     = regexp.MustCompile(`,"previousClose":null,"dayChange":null,"dayChangePercent":null,"dayGainTwd":null,"quoteDate":null,"realizedPLTwd":-?\d+,"fxRateMissing":false`)
	summaryFields = regexp.MustCompile(`,"dayChangeTwd":null,"dayChangePercent":null,"dayChangeComplete":(true|false),"dayDate":null,"dayChangePending":(?:true|false),"bookProfitTwd":(-?\d+|null),"realizedTwd":-?\d+,"totalReturnTwd":(-?\d+|null)`)
)

// withoutDayChange 拿掉 Node 沒有的欄位。每一檔和合計都要剛好有一組。
func withoutDayChange(t *testing.T, body string) *bytes.Buffer {
	t.Helper()
	if stocks, days := strings.Count(body, `"lastQuotedAt"`), len(dayFields.FindAllString(body, -1)); stocks != days || len(summaryFields.FindAllString(body, -1)) != 1 {
		t.Fatalf("%d 檔股票有 %d 組漲跌：%.600s", stocks, days, body)
	}
	return bytes.NewBufferString(summaryFields.ReplaceAllString(dayFields.ReplaceAllString(body, ""), ""))
}

var dividendTWD = regexp.MustCompile(`"totalDividendTwd":(\d+)`)

// settleDividends 把台幣股利換成 Node 的。2026-12-25 起每一筆先換算取整再加總，和股利頁相同，見 PARITY.md。
// 這裡一檔最多三筆，所以每檔最多差 1 元，合計最多差檔數。
func settleDividends(t *testing.T, got, want string) string {
	t.Helper()
	mine, theirs := dividendTWD.FindAllStringSubmatch(got, -1), dividendTWD.FindAllStringSubmatch(want, -1)
	if len(mine) != len(theirs) {
		return got
	}
	i := -1
	return dividendTWD.ReplaceAllStringFunc(got, func(string) string {
		i++
		x, _ := strconv.Atoi(mine[i][1])
		y, _ := strconv.Atoi(theirs[i][1])
		limit := 1
		if i == len(mine)-1 { // 最後一個是合計
			limit = len(mine)
		}
		if x-y > limit || y-x > limit {
			t.Errorf("第 %d 個台幣股利是 %d，應為 %d", i, x, y)
		}
		return theirs[i][0]
	})
}

func matchNode(t *testing.T, seed uint64) {
	goDB, nodeDB := testdb.New(t), testdb.New(t)
	seedRandom(t, goDB, rand.New(rand.NewPCG(seed, 1)))
	seedRandom(t, nodeDB, rand.New(rand.NewPCG(seed, 1)))
	requests := randomRequests(rand.New(rand.NewPCG(seed, 2)))
	responses := runNode(t, nodeDB, testapi.Start, scattered, requests)
	if len(responses) != len(requests) {
		t.Fatalf("Node 只回覆 %d 筆", len(responses))
	}
	h := newSite(t, goDB, roundTrip(func(r *http.Request) (*http.Response, error) { return reply(scattered(r.URL.String())), nil }))
	var goIDs, nodeIDs []string // 成對的「識別碼、代號」，把兩邊新增的資料換成同一個代號
	created := make([]string, len(requests))
	fill := func(text string) string {
		return reference.ReplaceAllStringFunc(text, func(m string) string {
			var n int
			_, _ = fmt.Sscanf(m, "{{%d}}", &n)
			if created[n] == "" {
				return "missing"
			}
			return created[n]
		})
	}
	same := func(text string, ids []string) string {
		return newMillis.ReplaceAllString(strings.NewReplacer(ids...).Replace(text), `"$1":"新"`)
	}
	// 持股清單只依代號排序，台股和美股代號相同時先後不固定。先列出代號的順序，相同代號的再依內容排。
	settle := func(text string) string {
		var body struct {
			Stocks  []json.RawMessage `json:"stocks"`
			Summary json.RawMessage   `json:"portfolioSummary"`
		}
		if json.Unmarshal([]byte(text), &body) != nil || body.Summary == nil {
			return text
		}
		var symbols, rows []string
		for _, row := range body.Stocks {
			var stock struct {
				Symbol string `json:"symbol"`
			}
			if err := json.Unmarshal(row, &stock); err != nil {
				t.Fatal(err)
			}
			symbols, rows = append(symbols, stock.Symbol), append(rows, stock.Symbol+" "+string(row))
		}
		slices.Sort(rows)
		return strings.Join(symbols, " ") + "\n" + strings.Join(rows, "\n") + "\n" + string(body.Summary)
	}
	seen := map[string]int{}
	for i, q := range requests {
		w := h.Do("u", q.Method, fill(q.Path), fill(q.Body))
		if q.Method == "GET" && q.Path == "/api/stocks" { // 2026-12-24 起多了每日漲跌與總報酬，見 PARITY.md。內容由 day_test.go 核對
			w.Body = withoutDayChange(t, w.Body.String())
		}
		want := responses[i]
		if id, ok := want.ID.(string); ok && w.Code == want.Status {
			created[i] = testapi.Read[struct{ ID string }](t, w, want.Status).ID
			goIDs, nodeIDs = append(goIDs, created[i], fmt.Sprintf("新%d", i)), append(nodeIDs, id, fmt.Sprintf("新%d", i))
		}
		got, expected := settle(same(w.Body.String(), goIDs)), settle(same(want.Text, nodeIDs))
		if q.Method == "GET" && q.Path == "/api/stocks" {
			got = settleDividends(t, got, expected)
		}
		if w.Code != want.Status || w.Code != 500 && got != expected {
			at := 0
			for at < min(len(got), len(expected)) && got[at] == expected[at] {
				at++
			}
			at = max(0, at-300)
			t.Fatalf("第 %d 個請求 %s %s %s\n得到 %d %.700s\n應為 %d %.700s", i, q.Method, fill(q.Path), q.Body, w.Code, got[min(at, len(got)):], want.Status, expected[min(at, len(expected)):])
		}
		kind := regexp.MustCompile(`/([sp]\d\d|\{\{\d+\}\}|foreign|theirplan|missing)`).ReplaceAllString(q.Path, "/*")
		summary := fmt.Sprint(q.Method, " ", kind, " ", w.Code)
		if w.Code >= 400 || strings.HasSuffix(q.Path, "process") || strings.HasSuffix(q.Path, "cleanup") {
			summary += " " + w.Body.String()
		}
		seen[summary]++
	}
	for _, key := range slices.Sorted(func(yield func(string) bool) {
		for k := range seen {
			if !yield(k) {
				return
			}
		}
	}) {
		t.Logf("%5d %s", seen[key], key)
	}
	for table, rows := range map[string]string{
		"stocks": "to_jsonb(x)", "stock_recurring": "to_jsonb(x)", "stock_settings": "to_jsonb(x)", "stock_dividends": "to_jsonb(x)",
		"stock_transactions": "CASE WHEN recurring_plan_id <> '' THEN to_jsonb(x) - 'id' ELSE to_jsonb(x) END",
	} {
		dump := func(s *store.Store, ids []string) []string {
			text := testdb.One[string](t, s, "SELECT COALESCE(string_agg(("+rows+")::text, E'\\n'), '') FROM "+table+" x")
			lines := strings.Split(same(text, ids), "\n")
			slices.Sort(lines)
			return lines
		}
		got, want := dump(goDB, goIDs), dump(nodeDB, nodeIDs)
		t.Logf("%s 最後有 %d 筆", table, len(got))
		if !slices.Equal(got, want) {
			t.Errorf("%s 不同，Go %d 筆，Node %d 筆", table, len(got), len(want))
			for i := range min(len(got), len(want), 200) {
				if got[i] != want[i] {
					t.Errorf("得到 %s\n應為 %s", got[i], want[i])
					break
				}
			}
		}
	}
}
