package dividends

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"math/rand/v2"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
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
	Status int      `json:"status"`
	Body   any      `json:"body"`
	Calls  []string `json:"calls"`
	Waits  []int64  `json:"waits"` // 毫秒
}

// runNode 讓現行 Node 程式在另一個內容相同的測試庫執行同一批請求。
func runNode(t *testing.T, s *store.Store, requests []nodeRequest, replies map[string]any) (out []nodeResponse) {
	t.Helper()
	in, err := json.Marshal(object{"user": "u", "now": testapi.Start.UnixMilli(), "requests": requests, "replies": replies})
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithTimeout(t.Context(), 6*time.Minute)
	defer cancel()
	cmd := exec.CommandContext(ctx, "node", "--experimental-transform-types", "--import", "./tests/setup/register.mjs", "server/testdata/stock-dividends.mjs")
	cmd.Dir = "../../.." // Node 從目前目錄尋找 lib/pgSyncWorker.cjs，找不到時會一直等待
	cmd.Env = []string{
		"PATH=" + os.Getenv("PATH"), "NODE_ENV=test", "TZ=UTC", "DATABASE_URL=" + s.Pool.Config().ConnString(),
		"ENV_PATH=" + filepath.Join(t.TempDir(), ".env"), "JWT_SECRET=synthetic-only", "API_TOKEN_ENCRYPTION_KEY=synthetic-only",
	}
	var stderr bytes.Buffer
	cmd.Stdin, cmd.Stderr = bytes.NewReader(in), &stderr
	b, err := cmd.Output()
	if err != nil {
		t.Fatalf("Node 執行失敗：%v\n%s", err, stderr.String())
	}
	lines := strings.Split(strings.TrimSpace(string(b)), "\n")
	if err := json.Unmarshal([]byte(lines[len(lines)-1]), &out); err != nil {
		t.Fatal(err)
	}
	if len(out) != len(requests) {
		t.Fatalf("Node 只回覆 %d 筆", len(out))
	}
	return out
}

func pick[T any](r *rand.Rand, list ...T) T { return list[r.IntN(len(list))] }

const nodeStocks = 20

var (
	nodeDays    = []string{"2025-12-30", "2026-01-02", "2026-01-05", "2026-01-06", "2026-01-07"}
	nodeReplies = map[string]any{
		twseDetail + "response=json&STK_NO=s01": detailOf("1.23456元", "33.3股"),
		twseDetail + "response=json&STK_NO=s02": detailOf("0", "50"),
		twseDetail + "response=json&STK_NO=s04": object{"stat": "ok", "data": []any{}},
		twseDetail + "response=json&STK_NO=s05": detailOf("無", "無"),
		"chart/S03":                             yahooDividends(map[string]float64{"2026-01-06": 0.2575, "2026-02-09": 1.005, "2026-02-20": 3}),
		"chart/S07":                             yahooDividends(map[string]float64{"2026-03-09": 0.0001}),
		"chart/S11":                             yahooDividends(map[string]float64{"2026-01-08": 2}), "chart/S15": yahooDividends(nil), "chart/S19": yahooDividends(nil),
	}
)

func isUS(i int) bool { return i%4 == 3 }

// 前 8 檔只有連結正確的資料，其餘夾雜舊版沒有連結的合成買進。
func seedRandom(t *testing.T, s *store.Store, r *rand.Rand) (dividends []string) {
	testdb.User(t, s, "u")
	testdb.User(t, s, "other")
	for _, v := range [][2]string{{"sec", "u"}, {"bank", "u"}, {"theirs", "other"}} {
		testdb.Exec(t, s, `INSERT INTO accounts (id, user_id, name, created_at) VALUES ($1, $2, $1, '2026-01-01')`, v[0], v[1])
	}
	testdb.Exec(t, s, `INSERT INTO stocks (id, user_id, symbol, name) VALUES ('foreign', 'other', 's00', '')`)
	testdb.Exec(t, s, `INSERT INTO stock_dividends (id, user_id, stock_id, date) VALUES ('dtheirs', 'other', 'foreign', '2026-01-05')`)
	n := 0
	for i := range nodeStocks {
		id, market := fmt.Sprintf("s%02d", i), "TW"
		if isUS(i) {
			market = "US"
		}
		testdb.Exec(t, s, `INSERT INTO stocks (id, user_id, symbol, name, market) VALUES ($1, 'u', $1, '名稱' || $1, $2)`, id, market)
		add := func(date string, shares, price float64, note, linked string) {
			n++
			addTrades(t, s, trade{id: fmt.Sprintf("t%03d", n), stock: id, date: date, shares: shares, price: price, note: note, linked: linked,
				account: []string{"sec", "bank", ""}[i%3], created: pick[any](r, int64(n), int64(n), nil)})
		}
		if i%5 != 4 { // 有些股票只靠股票股利，比較容易賣超
			add(pick(r, nodeDays[:2]...), pick(r, 3.0, 100, 333), 10, "", "")
		}
		given := 0.0
		for k := range 1 + r.IntN(4) {
			d, date := fmt.Sprintf("d%02d-%d", i, k), pick(r, nodeDays...)
			shares, cash := pick(r, 0.0, 1, 2, 2, 5.5), pick(r, 0.0, 10, 99.5)
			testdb.Exec(t, s, `INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend, stock_dividend_shares, account_id, note, created_at)
				VALUES ($1, 'u', $2, $3, $4, $5, $6, $7, $8)`, d, id, date, cash, shares, pick[any](r, "sec", "", nil), pick[any](r, "備註", "", nil), k)
			dividends = append(dividends, d)
			if shares == 0 {
				continue
			}
			given += shares
			switch {
			case i < 8 || r.IntN(3) == 0:
				add(date, shares, 0, StockNotePrefix+" | 連結", d)
			case r.IntN(5) == 0: // 對不到的舊資料
				add(pick(r, nodeDays...), pick(r, shares, 7), 0, StockNotePrefix, "")
			default:
				add(date, shares, 0, pick(r, StockNotePrefix, "股票股利配發 | 舊"), "")
			}
		}
		if i%2 == 0 && given > 0 {
			add("2026-01-08", -given, 12, "", "")
		}
	}
	return dividends
}

func randomRequests(r *rand.Rand, dividends []string) (out []nodeRequest) {
	var posts []string
	target := func() string {
		if len(posts) > 0 && r.IntN(3) == 0 {
			return pick(r, posts...)
		}
		return pick(r, append(dividends, "missing", "dtheirs")...)
	}
	for n := range 320 {
		i := r.IntN(nodeStocks)
		cash, price := pick(r, 0.0, 10, 99.5, 1000), pick(r, 10.0, 33.33, 200)
		body := object{
			"stockId": fmt.Sprintf("s%02d", i), "date": pick(r, append(nodeDays, "2026/1/9")...), "cashDividend": cash,
			"stockDividendShares": pick[any](r, 0, 0, 1, 2, "5.5", 0.0001), "accountId": pick(r, "sec", "sec", "bank", ""), "note": pick(r, "", "備註", " 前後空白 "),
		}
		if r.IntN(3) == 0 {
			body["reinvest"] = pick[any](r, true, true, 1, "true", false, nil)
			body["reinvestPrice"], body["reinvestShares"] = pick[any](r, price, fmt.Sprint(price)), cash/price
		}
		if r.IntN(6) == 0 {
			field := pick(r, "stockId", "date", "cashDividend", "stockDividendShares", "accountId", "note", "reinvest", "reinvestShares", "reinvestPrice")
			body[field] = pick[any](r, "", nil, 0, -1, "abc", " 5 ", 1.5, true, "2026-02-30", "1e400", "0x10", "theirs", "foreign")
		}
		if r.IntN(12) == 0 {
			delete(body, pick(r, "stockId", "date", "cashDividend", "stockDividendShares", "accountId", "note"))
		}
		b, _ := json.Marshal(body)
		next := pick(r,
			nodeRequest{"POST", api, string(b)},
			nodeRequest{"POST", api, string(b)},
			nodeRequest{"PUT", api + "/" + target(), string(b)},
			nodeRequest{"PUT", api + "/" + target(), string(b)},
			nodeRequest{"PUT", api + "/" + target(), string(b)},
			nodeRequest{"DELETE", api + "/" + target(), ""},
			nodeRequest{"POST", api + "/batch-delete", fmt.Sprintf(`{"ids":["%s","%s",null,5,"%s"]}`, target(), target(), target())},
			nodeRequest{"GET", api + "?" + pick(r, "", "stockId=s01", "stockId=s01;x", "dateFrom=2026/1/5", "dateTo=20260105", "dateFrom=bad", "dateTo=bad") +
				"&sortBy=" + pick(r, "", "symbol", "cash_dividend", "nope") + pick(r, "", "&sortDir=asc") +
				pick(r, "", "&page=1&pageSize=3", "&page=2x&pageSize=2", "&page=-1&pageSize=0", "&page=x&pageSize=2", "&page=9&pageSize=99999", "&page=1"), ""},
		)
		if n%40 == 20 {
			next = nodeRequest{"POST", api + "/sync" + pick(r, "", "", "?year=2026", "?year=2025", "?year=2009"), ""}
		}
		if next.Method == "POST" && next.Path == api {
			posts = append(posts, fmt.Sprintf("{{%d}}", len(out)))
		}
		out = append(out, next)
	}
	return append(out, nodeRequest{"POST", api + "/batch-delete", pick(r, `{"ids":[]}`, `{"ids":"d00-0"}`, `bad`)}, nodeRequest{"GET", api, ""})
}

// comparable 去掉 Node 沒有固定的順序：清單只有排序欄位的先後固定，同分的不固定，分頁時連是哪幾筆都不固定。
func comparable(path string, body any) any {
	u, _ := url.Parse(strings.ReplaceAll(path, ";", "%3B"))
	list, ok := body.([]any)
	page, paged := body.(map[string]any)
	if paged {
		list, ok = page["data"].([]any)
	}
	if !ok {
		return body
	}
	column := map[string]string{"symbol": "symbol", "cash_dividend": "cash_dividend"}[u.Query().Get("sortBy")]
	if column == "" {
		column = "date"
	}
	order, rows := make([]any, len(list)), make([]string, len(list))
	for i, row := range list {
		order[i] = row.(map[string]any)[column]
		b, _ := json.Marshal(row)
		rows[i] = string(b)
	}
	if paged {
		return []any{order, page["total"], page["page"], page["totalPages"]}
	}
	slices.Sort(rows)
	return []any{order, rows}
}

var (
	newMillis = regexp.MustCompile(`(created_at\\*":)1\d{12}\b`)
	newID     = regexp.MustCompile(`\b[0-9a-f]{32}\b`)
	holder    = regexp.MustCompile(`\{\{\d+\}\}`)
)

// 320 多個依序送出的請求，Go 與 Node 各在自己的資料庫執行，回應、對外連線與最後的資料都要相同。
func TestDividendsMatchNode(t *testing.T) {
	const seed = 20261224
	goDB, nodeDB := testdb.New(t), testdb.New(t)
	existing := seedRandom(t, goDB, rand.New(rand.NewPCG(seed, 1)))
	seedRandom(t, nodeDB, rand.New(rand.NewPCG(seed, 1)))
	var list [][]any
	for i, date := range []string{"115年01月05日", "115年01月05日", "115年01月07日", "115年01月09日", "115年02月03日", "115年02月20日", "115年3月4日"} {
		for k, kind := range []string{"息", "權息", "權"} {
			symbol := fmt.Sprintf("s%02d", (i*3+k)%6)
			list = append(list, exRight(date, symbol, []string{"1,234.5", "0.123", "2"}[k], kind))
		}
	}
	replies := map[string]any{twseList: listOf(list...)}
	for key, v := range nodeReplies {
		replies[key] = v
	}
	requests := randomRequests(rand.New(rand.NewPCG(seed, 2)), existing)
	responses := runNode(t, nodeDB, requests, replies)

	m := &market{replies: replies}
	h := m.api(t, goDB)
	var goIDs, nodeIDs []string // 成對的「識別碼、代號」，把兩邊新增的資料換成同一個代號
	created := make([]string, len(requests))
	fill := func(text string) string {
		return holder.ReplaceAllStringFunc(text, func(m string) string {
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
		text := newMillis.ReplaceAllString(strings.NewReplacer(ids...).Replace(string(b)), `${1}新`)
		return newID.ReplaceAllString(text, "其他新資料") // 修改與同步時產生、沒有回傳的識別碼
	}
	synced := 0.0
	seen := map[string]int{}
	for i, q := range requests {
		w := h.Do("u", q.Method, fill(q.Path), fill(q.Body))
		var body any
		if err := json.Unmarshal(w.Body.Bytes(), &body); err != nil {
			t.Fatalf("%v：%s", q, w.Body)
		}
		want := responses[i]
		if w.Code == 201 && want.Status == 201 {
			created[i] = body.(map[string]any)["id"].(string)
			for _, key := range []string{"id", "synthTxId", "dripTxId"} {
				a, _ := body.(map[string]any)[key].(string)
				b, _ := want.Body.(map[string]any)[key].(string)
				if (a == "") != (b == "") {
					t.Fatalf("第 %d 個請求 %s 只有一邊有 %s", i, q.Body, key)
				}
				if a != "" {
					goIDs = append(goIDs, a, fmt.Sprintf("新%d-%s", i, key))
					nodeIDs = append(nodeIDs, b, fmt.Sprintf("新%d-%s", i, key))
				}
			}
		}
		calls, waits := m.take()
		millis := []int64{}
		for _, d := range waits {
			millis = append(millis, d.Milliseconds())
		}
		slices.Sort(calls) // 美股的先後由資料庫決定
		slices.Sort(want.Calls)
		if !slices.Equal(calls, want.Calls) || !slices.Equal(millis, want.Waits) {
			t.Errorf("第 %d 個請求 %s\n連線 %q 等待 %v\n應為 %q 等待 %v", i, q.Path, calls, millis, want.Calls, want.Waits)
		}
		got, expected := same(comparable(q.Path, body), goIDs), same(comparable(q.Path, want.Body), nodeIDs)
		if w.Code != want.Status || w.Code != 500 && got != expected {
			t.Fatalf("第 %d 個請求 %s %s %s\n得到 %d %.1500s\n應為 %d %.1500s", i, q.Method, fill(q.Path), q.Body, w.Code, got, want.Status, expected)
		}
		text := ""
		if m, ok := body.(map[string]any); ok && w.Code != 500 {
			text, _ = m["error"].(string)
			if strings.Contains(q.Path, "/sync") && text == "" {
				text = w.Body.String()
				synced += m["synced"].(float64)
			}
		}
		seen[regexp.MustCompile(`[\d.-]+`).ReplaceAllString(fmt.Sprint(q.Method, " ", w.Code, " ", text), "#")]++
	}
	for key, n := range seen {
		t.Logf("%5d %s", n, key)
	}

	if synced < 5 {
		t.Errorf("同步只寫入 %v 筆，沒有比對到", synced)
	}
	for _, table := range []string{"stock_dividends", "stock_transactions"} {
		dump := func(s *store.Store, ids []string) []string {
			rows, err := s.Pool.Query(t.Context(), `SELECT to_jsonb(x) FROM `+table+` x`)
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
		got, want := dump(goDB, goIDs), dump(nodeDB, nodeIDs)
		if !slices.Equal(got, want) {
			t.Errorf("%s 最後的資料不同，Go %d 筆，Node %d 筆", table, len(got), len(want))
			for i := range min(len(got), len(want)) {
				if got[i] != want[i] {
					t.Errorf("得到 %s\n應為 %s", got[i], want[i])
				}
			}
		}
	}
}
