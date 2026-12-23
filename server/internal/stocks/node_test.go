package stocks

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"math/rand/v2"
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"regexp"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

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
	Status int `json:"status"`
	Body   any `json:"body"`
}

type nodeCall struct {
	args []any // 函式名稱與參數，不含使用者
	run  func(ctx context.Context, tx pgx.Tx) (any, error)
}

// runNode 讓現行 Node 程式在另一個內容相同的測試庫執行同一批函式與請求。
func runNode(t *testing.T, s *store.Store, calls []nodeCall, requests []nodeRequest) (answers []any, responses []nodeResponse) {
	t.Helper()
	args := make([][]any, len(calls))
	for i, c := range calls {
		args[i] = c.args
	}
	in, err := json.Marshal(map[string]any{"user": "u", "now": testapi.Start.UnixMilli(), "calls": args, "requests": requests})
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithTimeout(t.Context(), 2*time.Minute)
	defer cancel()
	cmd := exec.CommandContext(ctx, "node", "--experimental-transform-types", "--import", "./tests/setup/register.mjs", "server/testdata/stock-trades.mjs")
	cmd.Dir = "../../.." // Node 從目前目錄尋找 lib/pgSyncWorker.cjs，找不到時會一直等待
	cmd.Env = []string{
		"PATH=" + os.Getenv("PATH"), "NODE_ENV=test", "TZ=UTC", "DATABASE_URL=" + s.Pool.Config().ConnString(),
		"ENV_PATH=" + filepath.Join(t.TempDir(), ".env"), "JWT_SECRET=synthetic-only", "API_TOKEN_ENCRYPTION_KEY=synthetic-only",
	}
	var stderr bytes.Buffer
	cmd.Stdin, cmd.Stderr = bytes.NewReader(in), &stderr
	out, err := cmd.Output()
	if err != nil {
		t.Fatalf("Node 執行失敗：%v\n%s", err, stderr.String())
	}
	lines := strings.Split(strings.TrimSpace(string(out)), "\n")
	var result struct {
		Answers   []any          `json:"answers"`
		Responses []nodeResponse `json:"responses"`
	}
	if err := json.Unmarshal([]byte(lines[len(lines)-1]), &result); err != nil {
		t.Fatal(err)
	}
	return result.Answers, result.Responses
}

func pick[T any](r *rand.Rand, list ...T) T { return list[r.IntN(len(list))] }

var (
	tradeDays  = []string{"2025-12-30", "2025-12-31", "2026-01-02", "2026-01-05", "2026-01-06", "2026-01-07", "2028-01-03"}
	tradeNotes = []string{"", "", "", "", "備註", "[SYNTH] 股票股利配發 | x", "股票股利配發", " \u3000[DRIP] 股利再投資 | 每股 $9", "一般：[DRIP] 股利再投資"}
)

func quantity(r *rand.Rand, us bool) float64 {
	if us {
		return pick(r, 0.1, 0.2, 0.3, 0.7, 1, 1.1, 2.5, 0.000123)
	}
	return float64(pick(r, 1, 2, 3, 5, 10, 999, 1000))
}

const nodeStocks = 36

func stockID(i int) string { return fmt.Sprintf("s%02d", i) }
func isUS(i int) bool      { return i%4 == 3 }

// seedRandom 用固定的亂數種子建立資料，兩個資料庫的內容會完全相同。
// 前 6 檔的建立時間都不同，用來核對清單的排序；其餘有同一毫秒與沒有時間的舊資料。
func seedRandom(t *testing.T, s *store.Store, r *rand.Rand) (trades int) {
	testdb.User(t, s, "u")
	testdb.User(t, s, "other")
	addAccount(t, s, "u", "sec1", "securities", "證券帳戶")
	addAccount(t, s, "u", "sec2", "", "證券帳戶")
	addAccount(t, s, "u", "bank", "bank", "銀行")
	addAccount(t, s, "other", "theirs", "securities", "證券帳戶")
	testdb.Exec(t, s, `INSERT INTO exchange_rates (user_id, currency, rate_to_twd, updated_at, is_manual) VALUES ('u', 'USD', '31.1234', 1, 1)`)
	testdb.Exec(t, s, `INSERT INTO stock_settings (user_id, fee_rate, fee_discount, fee_min_lot, fee_min_odd, sell_tax_rate_stock, sell_tax_rate_etf, sell_tax_rate_warrant, sell_tax_min)
		VALUES ('u', 0.001425, 0.65, 20, 1, 0.003, 0.001, NULL, 2)`)
	addStock(t, s, "other", "foreign", "TW", "stock")
	addTrades(t, s, "other", row{id: "theirs", stock: "foreign", date: "2026-01-02", kind: "buy", shares: 5, price: 5})
	for i := range nodeStocks {
		market := pick(r, "TW", "TW", "tw") // Node 啟動時會把空白的市場補成 TW，所以不放
		if isUS(i) {
			market = "US"
		}
		testdb.Exec(t, s, `INSERT INTO stocks (id, user_id, symbol, name, market, stock_type) VALUES ($1, 'u', $1, '名稱' || $1, $2, $3)`,
			stockID(i), market, pick[any](r, "stock", "stock", "stock", "stock", "etf", "warrant", nil, ""))
		for range r.IntN(3) {
			testdb.Exec(t, s, `INSERT INTO stock_dividends (id, user_id, stock_id, date, stock_dividend_shares) VALUES ($1, 'u', $2, $3, $4)`,
				fmt.Sprintf("d%d-%d", i, r.IntN(1e9)), stockID(i), pick(r, tradeDays[:3]...), pick(r, 0, 1, 1, 1.0004, 2))
		}
		for range r.IntN(16) {
			trades++
			created := any(int64(trades))
			if i >= 6 {
				created = pick[any](r, nil, int64(1), int64(1), int64(2))
			}
			kind, price := pick(r, "buy", "buy", "buy", "sell"), pick(r, 9.99, 50, 587, 1234.5678)
			note, linked, shares := pick(r, tradeNotes...), pick(r, "", "", "", "d1"), quantity(r, isUS(i))
			if kind == "buy" && r.IntN(5) == 0 { // 舊版的股票股利
				price, note, linked, shares = 0, pick(r, "[SYNTH] 股票股利配發", "股票股利配發 | 舊"), "", pick(r, 1.0, 1, 2)
			}
			testdb.Exec(t, s, `INSERT INTO stock_transactions (id, user_id, stock_id, date, type, shares, price, fee, tax, account_id, note, linked_dividend_id, day_trade, created_at)
				VALUES ($1, 'u', $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13)`,
				fmt.Sprintf("t%04d", trades), stockID(i), pick(r, tradeDays...), kind, shares, price,
				pick[any](r, nil, 0, 20, 1.5, 0.07), pick[any](r, nil, 0, 3, 0.33), pick[any](r, nil, "", "sec1", "sec1", "sec1", "sec2", "bank"),
				note, linked, pick(r, 0, 0, 0, 1), created)
		}
	}
	// 舊版升級上來的資料庫沒有這些限制，可能留著股數是 0 的買進。Node 的浮點數計算會得到 NaN。
	testdb.Exec(t, s, `ALTER TABLE stock_transactions DROP CONSTRAINT stock_transactions_shares_check, DROP CONSTRAINT stock_transactions_price_check,
		DROP CONSTRAINT stock_transactions_fee_check, DROP CONSTRAINT stock_transactions_tax_check, DROP CONSTRAINT stock_transactions_type_check,
		DROP CONSTRAINT stock_transactions_day_trade_check, DROP CONSTRAINT stock_transactions_values_nonnegative`)
	addStock(t, s, "u", "zero", "TW", "stock")
	addTrades(t, s, "u",
		row{id: "z1", stock: "zero", date: "2026-01-02", kind: "buy", price: 5},
		row{id: "z2", stock: "zero", date: "2026-01-05", kind: "buy", shares: 2, price: 10},
		row{id: "z3", stock: "zero", date: "2026-01-06", kind: "sell", shares: 1, price: 12})
	return trades
}

// plain 把 Go 的結果轉成和 Node 的 JSON 相同的形狀。
func plain(t *testing.T, v any) any {
	t.Helper()
	b, err := json.Marshal(v)
	if err != nil {
		t.Fatal(err)
	}
	var out any
	if err := json.Unmarshal(b, &out); err != nil {
		t.Fatal(err)
	}
	return out
}

func randomCalls(r *rand.Rand, trades int) (calls []nodeCall) {
	add := func(run func(context.Context, pgx.Tx) (any, error), args ...any) {
		calls = append(calls, nodeCall{args, run})
	}
	anyID := func() string { return fmt.Sprintf("t%04d", 1+r.IntN(trades)) }
	someIDs := func() []string {
		ids := []string{}
		for range r.IntN(4) {
			ids = append(ids, anyID())
		}
		return ids
	}
	add(func(ctx context.Context, tx pgx.Tx) (any, error) { return LoadSettings(ctx, tx, "u") }, "getStockSettings")
	for n := range 60 {
		i := r.IntN(nodeStocks)
		stock, date, shares, exclude := stockID(i), pick(r, tradeDays...), quantity(r, isUS(i)), pick(r, "", anyID())
		account := pick(r, "", "sec1", "sec1", "sec2")
		if n < nodeStocks {
			stock = stockID(n)
			add(func(ctx context.Context, tx pgx.Tx) (any, error) {
				return HasAmbiguousLegacyDividends(ctx, tx, "u", stock)
			}, "hasAmbiguousLegacyStockDividendTransactions", stock)
			add(func(ctx context.Context, tx pgx.Tx) (any, error) {
				return HasUnmatchedLegacyDividends(ctx, tx, "u", stock)
			}, "hasUnmatchedLegacyStockDividendTransactions", stock)
			add(func(ctx context.Context, tx pgx.Tx) (any, error) {
				return CannotExportLegacyDividends(ctx, tx, "u", stock)
			}, "cannotExportLegacyStockDividends", stock)
			o := RealizedOptions{pick(r, "", "2026-01-01"), pick(r, "", "2026-01-06"), pick(r, "", stock)}
			add(func(ctx context.Context, tx pgx.Tx) (any, error) { return LoadRealized(ctx, tx, testapi.Start, "u", o) },
				"getStockRealizedPl", map[string]string{"dateFrom": o.DateFrom, "dateTo": o.DateTo, "stockId": o.StockID})
		}
		add(func(ctx context.Context, tx pgx.Tx) (any, error) { return SharesAtClose(ctx, tx, "u", stock, date) }, "getSharesAtClose", stock, date)
		add(func(ctx context.Context, tx pgx.Tx) (any, error) {
			return HasQualifyingDayTradePurchase(ctx, tx, "u", stock, date, shares, account, exclude)
		}, "hasQualifyingDayTradePurchase", stock, date, shares, account, exclude)

		changes, sent := []TradeChange{}, []map[string]any{}
		for k := range r.IntN(3) {
			c := TradeChange{ // 同一次變更不會有重複的識別碼
				ID: pick(r, fmt.Sprintf("new%d", k), fmt.Sprintf("t%04d", 1+(r.IntN(trades/2)*2+k)%trades)), StockID: stock, Date: pick(r, date, tradeDays[2]), Type: pick(r, "buy", "sell"), Shares: quantity(r, isUS(i)),
				Price: pick(r, 0.0, 10), AccountID: account, DayTrade: r.IntN(2) == 0, LinkedDividendID: pick(r, "", "", "d1"),
			}
			changes = append(changes, c)
			sent = append(sent, map[string]any{
				"id": c.ID, "stockId": c.StockID, "date": c.Date, "type": c.Type, "shares": c.Shares, "price": c.Price,
				"accountId": c.AccountID, "dayTrade": c.DayTrade, "linkedDividendId": c.LinkedDividendID,
			})
		}
		deleted := someIDs()
		add(func(ctx context.Context, tx pgx.Tx) (any, error) {
			return HasValidDayTradeCoverage(ctx, tx, "u", changes, deleted)
		}, "hasValidDayTradeCoverageAfterChanges", sent, deleted)

		added, entries := []TradeShares{}, []map[string]any{}
		for range r.IntN(3) {
			e := TradeShares{pick(r, tradeDays...), pick(r, "buy", "sell"), quantity(r, isUS(i)), pick(r, 0.0, 10), pick(r, tradeNotes...), pick(r, "", "", "d1")}
			added = append(added, e)
			entries = append(entries, map[string]any{"stock_id": stock, "date": e.Date, "type": e.Type, "shares": e.Shares, "price": e.Price, "note": e.Note, "linked_dividend_id": e.DividendID})
		}
		gone, given, sentDividends := []string{pick(r, "d1", "none")}, []DividendShares{}, []map[string]any{}
		if r.IntN(2) == 0 {
			d := DividendShares{"d1", pick(r, tradeDays...), quantity(r, isUS(i))}
			given = append(given, d)
			sentDividends = append(sentDividends, map[string]any{"id": d.ID, "stock_id": stock, "date": d.Date, "stock_dividend_shares": d.Shares})
		}
		both := []string{stock, stockID((i + 1) % nodeStocks)}
		add(func(ctx context.Context, tx pgx.Tx) (any, error) {
			return FindWorsenedHolding(ctx, tx, "u", both, HoldingChanges{RemovedTrades: deleted, AddedTrades: added, RemovedDividends: gone, AddedDividends: given})
		}, "findWorsenedHolding", both, map[string]any{"removedTrades": deleted, "addedTrades": entries, "removedDividends": gone, "addedDividends": sentDividends})
	}
	return calls
}

// randomRequests 大多是合理的請求，其餘夾雜各種看不懂的內容。{{n}} 代表第 n 個請求新增的交易。
func randomRequests(r *rand.Rand, trades int) (out []nodeRequest) {
	var posts []string
	target := func() string {
		if len(posts) > 0 && r.IntN(3) == 0 {
			return pick(r, posts...)
		}
		if r.IntN(12) == 0 {
			return pick(r, "theirs", "missing")
		}
		return fmt.Sprintf("t%04d", 1+r.IntN(trades))
	}
	for range 260 {
		i := r.IntN(nodeStocks)
		body := map[string]any{
			"stockId": stockID(i), "type": pick(r, "buy", "buy", "sell"), "date": pick(r, tradeDays...),
			"shares": quantity(r, isUS(i)), "price": pick[any](r, 9.99, 50, "587", "666.6666666666667", 1234.5678),
			"accountId": pick(r, "sec1", "sec1", "sec2", "bank", ""), "note": pick(r, tradeNotes...),
		}
		if r.IntN(3) == 0 {
			body["dayTrade"] = pick[any](r, true, true, "是", "false", false, nil)
		}
		if r.IntN(3) == 0 {
			body["fee"], body["tax"] = pick[any](r, 0, 12.5, "7", "", nil), pick[any](r, 0, 3, "0.5", "", nil)
		}
		if r.IntN(6) == 0 {
			field := pick(r, "stockId", "type", "date", "shares", "price", "accountId", "note", "fee", "tax", "dayTrade")
			body[field] = pick[any](r, "", nil, 0, -1, "abc", " 5 ", 1.5, true, "20260105", "2026/1/5", "1e400", "0x10", "theirs", "foreign", "1_000", map[string]any{})
			if _, object := body["note"].(map[string]any); object {
				body["note"] = 5 // 備註送成物件時 Node 會存 JSON 文字，Go 存空字串
			}
		}
		if r.IntN(20) == 0 {
			delete(body, pick(r, "stockId", "type", "date", "shares", "price", "accountId", "note"))
		}
		b, _ := json.Marshal(body)
		stock := stockID(r.IntN(6))
		next := pick(r,
			nodeRequest{"POST", "/api/stock-transactions", string(b)},
			nodeRequest{"POST", "/api/stock-transactions", string(b)},
			nodeRequest{"PUT", "/api/stock-transactions/" + target(), string(b)},
			nodeRequest{"PUT", "/api/stock-transactions/" + target(), string(b)},
			nodeRequest{"DELETE", "/api/stock-transactions/" + target(), ""},
			pick(r,
				nodeRequest{"POST", "/api/stock-transactions/batch-delete", fmt.Sprintf(`{"ids":["%s","%s","%s",null,5]}`, target(), target(), target())},
				nodeRequest{"POST", "/api/stock-transactions/batch-delete", pick(r, `{"ids":[]}`, `{}`, `{"ids":"t0001"}`, `bad`)},
				nodeRequest{"GET", "/api/stock-realized" + pick(r, "", "?stockId="+stock), ""},
				nodeRequest{"GET", "/api/stock-realized-pl", ""},
				nodeRequest{"GET", "/api/stock-transactions?stockId=" + stock + pick(r, "", "&dateFrom=2026/1/2", "&dateTo=20260105", "&dateFrom=bad", "&dateTo=bad") +
					"&sortBy=" + pick(r, "", "type", "symbol", "shares", "price", "fee", "tax", "subtotal", "nope") + pick(r, "", "&sortDir=asc") +
					pick(r, "", "&page=1&pageSize=3", "&page=2x&pageSize=2", "&page=-1&pageSize=0", "&page=x&pageSize=2", "&page=9&pageSize=99999", "&page=1"), ""},
			),
		)
		if next.Method == "POST" && !strings.HasSuffix(next.Path, "delete") {
			posts = append(posts, fmt.Sprintf("{{%d}}", len(out)))
		}
		out = append(out, next)
	}
	return out
}

var newMillis = regexp.MustCompile(`"created_at":1\d{12}\b`)

// 同一批函式與 260 個依序送出的請求，Go 與 Node 各在自己的資料庫執行，回應與最後的資料都要相同。
func TestTradesMatchNode(t *testing.T) {
	const seed = 20261223
	goDB, nodeDB := testdb.New(t), testdb.New(t)
	trades := seedRandom(t, goDB, rand.New(rand.NewPCG(seed, 1)))
	seedRandom(t, nodeDB, rand.New(rand.NewPCG(seed, 1)))
	r := rand.New(rand.NewPCG(seed, 2))
	calls, requests := randomCalls(r, trades), randomRequests(r, trades)
	answers, responses := runNode(t, nodeDB, calls, requests)
	if len(answers) != len(calls) || len(responses) != len(requests) {
		t.Fatalf("Node 只回覆 %d／%d 筆", len(answers), len(responses))
	}

	seen := map[string]int{}
	tx, err := goDB.Pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	for i, c := range calls {
		got, err := c.run(t.Context(), tx)
		if err != nil {
			t.Fatalf("%v：%v", c.args, err)
		}
		if g := plain(t, got); !reflect.DeepEqual(g, answers[i]) {
			t.Errorf("%v\n得到 %v\n應為 %v", c.args, g, answers[i])
		}
		if ok, isBool := got.(bool); isBool {
			seen[fmt.Sprintf("%v %v", c.args[0], ok)]++
		} else if worse, ok := got.(*WorsenedHolding); ok {
			seen[fmt.Sprintf("%v %v", c.args[0], worse == nil)]++
		}
	}

	if err := tx.Rollback(t.Context()); err != nil {
		t.Fatal(err)
	}

	h := testapi.New(t, goDB, RegisterTrades)
	var goIDs, nodeIDs []string // 成對的「識別碼、代號」，把兩邊新增的交易換成同一個代號
	created := make([]string, len(requests))
	fill := func(text string) string {
		return regexp.MustCompile(`\{\{\d+\}\}`).ReplaceAllStringFunc(text, func(m string) string {
			var n int
			_, _ = fmt.Sscanf(m, "{{%d}}", &n)
			if created[n] == "" {
				return "missing"
			}
			return created[n]
		})
	}
	same := func(v any, ids []string) string {
		b, err := json.Marshal(v)
		if err != nil {
			t.Fatal(err)
		}
		return newMillis.ReplaceAllString(strings.NewReplacer(ids...).Replace(string(b)), `"created_at":"新"`)
	}
	for i, q := range requests {
		w := send(t, h, q.Method, fill(q.Path), fill(q.Body))
		var body any
		if err := json.Unmarshal(w.Body.Bytes(), &body); err != nil {
			t.Fatalf("%v：%s", q, w.Body)
		}
		want := responses[i]
		if w.Code == 201 && want.Status == 201 {
			created[i] = body.(map[string]any)["id"].(string)
			goIDs = append(goIDs, created[i], fmt.Sprintf("新%d", i))
			nodeIDs = append(nodeIDs, want.Body.(map[string]any)["id"].(string), fmt.Sprintf("新%d", i))
		}
		if w.Code != want.Status || (w.Code != 500 && same(body, goIDs) != same(want.Body, nodeIDs)) {
			got, expected := same(body, goIDs), same(want.Body, nodeIDs)
			at := 0
			for at < min(len(got), len(expected)) && got[at] == expected[at] {
				at++
			}
			at = max(0, at-200)
			t.Fatalf("第 %d 個請求 %s %s %s\n得到 %d %.900s\n應為 %d %.900s", i, q.Method, fill(q.Path), q.Body, w.Code, got[min(at, len(got)):], want.Status, expected[min(at, len(expected)):])
		}
		text := ""
		if m, ok := body.(map[string]any); ok && w.Code != 500 {
			text, _ = m["error"].(string)
		}
		seen[regexp.MustCompile(`[\d.-]+`).ReplaceAllString(fmt.Sprint(q.Method, " ", w.Code, " ", text), "#")]++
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

	dump := func(s *store.Store, ids []string) []string {
		rows, err := s.Pool.Query(t.Context(), `SELECT to_jsonb(x) FROM stock_transactions x`)
		if err != nil {
			t.Fatal(err)
		}
		list, err := pgx.CollectRows(rows, pgx.RowTo[map[string]any])
		if err != nil {
			t.Fatal(err)
		}
		out := make([]string, len(list))
		for i, v := range list {
			out[i] = same(v, ids)
		}
		slices.Sort(out)
		return out
	}
	if got, want := dump(goDB, goIDs), dump(nodeDB, nodeIDs); !slices.Equal(got, want) {
		t.Errorf("最後的資料不同，Go %d 筆，Node %d 筆", len(got), len(want))
		for i := range min(len(got), len(want)) {
			if got[i] != want[i] {
				t.Errorf("得到 %s\n應為 %s", got[i], want[i])
			}
		}
	}
}
