package dashboard

import (
	"bytes"
	"context"
	"encoding/json/v2"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"math"
	"math/rand/v2"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/noderef"
	"github.com/es94111/AssetPilot/server/internal/reports"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/tasks"
	"github.com/es94111/AssetPilot/server/internal/testdb"
	"github.com/es94111/AssetPilot/server/internal/usersettings"
)

type nodeCall struct {
	Name string `json:"name"`
	Now  int64  `json:"now"`
	Args []any  `json:"args"`

	user string
	run  func(ctx context.Context, d *core.Deps, tx pgx.Tx) (any, error)
}

// runNode 讓現行 Node 程式在同一個測試庫執行同一批函式。
func runNode(t *testing.T, s *store.Store, market map[string]string, calls []nodeCall) []any {
	t.Helper()
	in, err := json.Marshal(map[string]any{"market": market, "calls": calls})
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithTimeout(t.Context(), 6*time.Minute)
	defer cancel()
	cmd := noderef.Command(t, ctx, "reports-dashboard.mjs")
	cmd.Env = []string{
		"PATH=" + os.Getenv("PATH"), "NODE_ENV=test", "TZ=UTC", "LANG=en_US.UTF-8", "DATABASE_URL=" + s.Pool.Config().ConnString(),
		"ENV_PATH=" + filepath.Join(t.TempDir(), ".env"), "JWT_SECRET=synthetic-only", "API_TOKEN_ENCRYPTION_KEY=synthetic-only",
	}
	var stderr bytes.Buffer
	cmd.Stdin, cmd.Stderr = bytes.NewReader(in), &stderr
	raw, err := cmd.Output()
	if err != nil {
		t.Fatalf("Node 執行失敗：%v\n%s", err, stderr.String())
	}
	lines := bytes.Split(bytes.TrimSpace(raw), []byte("\n"))
	var out []any
	if err := json.Unmarshal(lines[len(lines)-1], &out); err != nil || len(out) != len(calls) {
		t.Fatalf("Node 的輸出不完整：%v，%d 筆", err, len(out))
	}
	return out
}

func marketKey(r *http.Request) string {
	q := r.URL.Query()
	return r.URL.Hostname() + " " + q.Get("stockNo") + q.Get("stkno") + " " + q.Get("date") + q.Get("d")
}

type marketStub struct{ answers map[string]string }

func (m marketStub) RoundTrip(r *http.Request) (*http.Response, error) {
	body, ok := m.answers[marketKey(r)]
	if !ok {
		body = "{}"
	}
	return &http.Response{StatusCode: 200, Header: http.Header{}, Body: io.NopCloser(strings.NewReader(body))}, nil
}

// diff 列出兩份 JSON 不同的地方。
func diff(path string, got, want any) []string {
	switch w := want.(type) {
	case map[string]any:
		g, ok := got.(map[string]any)
		if !ok {
			break
		}
		var out []string
		for k, v := range w {
			if _, ok := g[k]; !ok {
				out = append(out, path+"/"+k+" 不見了")
				continue
			}
			out = append(out, diff(path+"/"+k, g[k], v)...)
		}
		for k := range g {
			if _, ok := w[k]; !ok {
				out = append(out, path+"/"+k+" 是多出來的")
			}
		}
		return out
	case []any:
		g, ok := got.([]any)
		if !ok || len(g) != len(w) {
			break
		}
		var out []string
		for i := range w {
			out = append(out, diff(fmt.Sprintf("%s/%d", path, i), g[i], w[i])...)
		}
		return out
	default:
		if got == want {
			return nil
		}
	}
	return []string{fmt.Sprintf("%s：得到 %v，應為 %v", path, got, want)}
}

func plain(t *testing.T, v any) any {
	t.Helper()
	b, err := json.Marshal(v)
	if err != nil {
		t.Fatal(err)
	}
	if bytes.Contains(b, []byte("-0,")) || bytes.Contains(b, []byte("-0}")) || bytes.Contains(b, []byte("-0]")) {
		t.Errorf("輸出了負零：%s", b)
	}
	var out any
	if err := json.Unmarshal(b, &out); err != nil {
		t.Fatal(err)
	}
	return out
}

func pick[T any](r *rand.Rand, list ...T) T { return list[r.IntN(len(list))] }

// scene 是一個使用者與他的資料所在的時間點。資料集中在 at 前後，用來測試換日、換月、換年與閏年。
type scene struct {
	user, zone string
	at         time.Time
}

func at(text string) time.Time {
	v, err := time.Parse(time.RFC3339, text)
	if err != nil {
		panic(err)
	}
	return v
}

var scenes = []scene{
	{"u0", "Asia/Taipei", at("2026-12-31T16:00:00Z")},         // 台北已經是 2027 年，UTC 還是 2026 年
	{"u1", "America/Los_Angeles", at("2028-03-01T07:30:00Z")}, // 洛杉磯還在閏年 2 月 29 日
	{"u2", "Pacific/Kiritimati", at("2026-07-30T10:00:00Z")},  // 比 UTC 早 14 小時，剛好是 31 日的 0 點
	{"u3", "Asia/Taipei", at("2027-03-31T04:00:00Z")},         // 上個月沒有 31 日
	{"u4", "", at("2026-08-15T04:00:00Z")},                    // 沒有設定時區
	{"u5", "Pacific/Pago_Pago", at("2027-01-01T10:59:59Z")},   // 還在 2026 年
}

// seedMarket 產生月結收盤價的回應。結尾是 4 的只有櫃買中心查得到，結尾是 9 的兩邊都查不到。
func seedMarket() map[string]string {
	out := map[string]string{}
	for i, symbol := range symbols {
		for year := 2026; year <= 2028; year++ {
			for month := time.January; month <= time.December; month++ {
				last := time.Date(year, month+1, 0, 0, 0, 0, 0, time.UTC)
				roc := fmt.Sprintf("%d/%02d/%02d", year-1911, month, last.Day())
				row := fmt.Sprintf(`["%s","1,000","2,000","1","1","1","%d.%02d"]`, roc, 1000+i*37+int(month), i+int(month))
				switch symbol[len(symbol)-1] {
				case '9':
				case '4':
					out["www.tpex.org.tw "+symbol+" "+roc] = `{"aaData":[` + row + `]}`
				default:
					out["www.twse.com.tw "+symbol+" "+last.Format("20060102")] = `{"stat":"OK","data":[["` + roc[:7] + `01","","","","","","3"],` + row + `]}`
				}
			}
		}
	}
	return out
}

func TestSameAsNode(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	r := rand.New(rand.NewPCG(18, 20261223))
	seed(t, s, r)
	market := seedMarket()
	calls := randomCalls(r)
	started := time.Now()
	want := runNode(t, s, market, calls)
	t.Logf("Node 執行 %v", time.Since(started).Round(time.Millisecond))

	const closes = `SELECT COALESCE(string_agg(concat_ws(' ', symbol, year_month, close_price, close_date), E'\n' ORDER BY symbol, year_month), '') FROM stock_month_close_prices`
	saved := testdb.One[string](t, s, closes)
	testdb.Exec(t, s, `DELETE FROM stock_month_close_prices WHERE updated_at <> 1`) // 留下測試資料原有的快取
	// 每個使用者的呼叫各用一份時鐘，才能同時核對。
	start := time.Now()
	groups := map[string][]int{}
	for i, c := range calls {
		groups[c.user] = append(groups[c.user], i)
	}
	t.Run("核對", func(t *testing.T) {
		for user, indexes := range groups {
			t.Run(user, func(t *testing.T) {
				t.Parallel()
				compareCalls(t, s, market, calls, want, indexes)
			})
		}
	})
	t.Logf("Go 核對 %d 次呼叫，%v", len(calls), time.Since(start).Round(time.Millisecond))
	// Node 連還沒持有的月份也抓，Go 只抓月底有持股的，抓到的內容要相同。
	got, all := strings.Split(testdb.One[string](t, s, closes), "\n"), strings.Split(saved, "\n")
	for _, row := range got {
		if !slices.Contains(all, row) {
			t.Errorf("收盤價快取多了 %s，Node 存的是\n%s", row, saved)
		}
	}
	if len(got) < 20 {
		t.Errorf("只補抓了 %d 筆收盤價，Node 有 %d 筆", len(got), len(all))
	}
}

func compareCalls(t *testing.T, s *store.Store, market map[string]string, calls []nodeCall, want []any, indexes []int) {
	now := time.Time{}
	log := slog.New(slog.NewTextHandler(t.Output(), nil))
	d := &core.Deps{
		Env: config.FromMap(nil), Store: s, Log: log, Tasks: tasks.New(log), Now: func() time.Time { return now },
		HTTP: &http.Client{Transport: marketStub{market}},
	}
	seen := map[string]int{}
	for _, i := range indexes {
		c := calls[i]
		now = time.UnixMilli(c.Now)
		var got any
		var err error
		if c.Name == "getFullMoonInfoBoardData" {
			var board reports.InfoBoard
			board, err = reports.LoadInfoBoard(t.Context(), d, c.user)
			d.Tasks.Wait()
			if err == nil && board.PricesPending { // 機器太忙，超過等待時間
				board, err = reports.LoadInfoBoard(t.Context(), d, c.user)
			}
			fields := plain(t, board).(map[string]any)
			delete(fields, "incompleteMonths") // 這四個 Node 沒有
			delete(fields, "pricesPending")
			delete(fields, "missingRates")
			delete(fields, "unpricedStocks")
			got = fields
		} else {
			err = s.ReadSnapshot(t.Context(), func(tx pgx.Tx) error {
				var err error
				got, err = c.run(t.Context(), d, tx)
				return err
			})
		}
		if err != nil {
			got = map[string]any{"thrown": err.Error()}
			seen["日期顛倒"]++
			if !errors.Is(err, reports.ErrInvalidDateRange) {
				t.Errorf("第 %d 個 %s %v：%v", i, c.Name, c.Args, err)
			}
		}
		expected := want[i]
		if c.Name == "getFullMoonInfoBoardData" {
			expected = settleBoard(t, got.(map[string]any), expected.(map[string]any))
		}
		if lines := diff("", plain(t, got), expected); len(lines) > 0 {
			t.Errorf("第 %d 個 %s %v 在 %s\n%s", i, c.Name, c.Args, now.UTC().Format(time.RFC3339), strings.Join(lines[:min(len(lines), 8)], "\n"))
		}
		seen[c.Name]++
	}
	t.Logf("核對 %v", seen)
}

// settleBoard 處理年度月表刻意和 Node 不同的地方，見 PARITY.md。其他欄位照常逐一核對。
//
// 2026-12-25 起：
//   - 支出照發票拆到各分類，所以只核對每個月的合計，各類由 internal/consistency 核對。
//   - 資產與負債改用總資產的算法。Go 每個帳戶一列、順序不變，已經結束的月份仍要和 Node 差不到 1 元。
//     Node 在帳戶建立以前是 0、沒有匯率當成 1 比 1，這兩種不核對，股票由 internal/consistency 核對。
func settleBoard(t *testing.T, got, want map[string]any) map[string]any {
	t.Helper()
	out := plain(t, want).(map[string]any) // 同一份答案可能用到兩次，不能改到原本的
	section := func(board map[string]any, i int) map[string]any { return board["sections"].([]any)[i].(map[string]any) }
	columns := func(rows []any) (sums [12]float64) {
		for _, r := range rows {
			for m, v := range r.(map[string]any)["values"].([]any) {
				sums[m] += v.(float64)
			}
		}
		return sums
	}
	mine, theirs := section(got, 3)["rows"].([]any), section(out, 3)["rows"].([]any)
	a, b := columns(mine), columns(theirs)
	for m := range a {
		if math.Abs(a[m]-b[m]) > float64(len(mine)+len(theirs))/2 { // 每一列各自取整
			t.Errorf("%d 月的支出合計是 %v，應為 %v", m+1, a[m], b[m])
		}
	}
	section(out, 3)["rows"] = mine
	last := int(out["visibleThroughMonthIndex"].(float64))
	for _, i := range []int{0, 2} {
		mine, theirs := section(got, i)["rows"].([]any), section(out, i)["rows"].([]any)
		for n, r := range theirs {
			want := r.(map[string]any)
			if want["group"] == "投資" {
				break
			}
			got := mine[n].(map[string]any)
			if got["group"] != want["group"] || got["item"] != want["item"] {
				t.Fatalf("第 %d 個帳戶是 %v %v，應為 %v %v", n, got["group"], got["item"], want["group"], want["item"])
			}
			a, b := got["values"].([]any), want["values"].([]any)
			known := slices.ContainsFunc(a, func(v any) bool { return v.(float64) != 0 })
			for m := range last {
				if x, y := a[m].(float64), b[m].(float64); known && y != 0 && math.Abs(x-y) > 1 {
					t.Errorf("%v %v 的 %d 月是 %v，應為 %v", got["group"], got["item"], m+1, x, y)
				}
			}
		}
		section(out, i)["rows"] = mine
	}
	// 現金股利只算到今天，幣別依市場而不是股票的 currency 欄位，和持股頁相同，由 internal/consistency 核對。其他收入照常。
	for _, b := range []map[string]any{got, out} {
		rows := section(b, 1)["rows"].([]any)
		if n := len(rows); n > 0 && rows[n-1].(map[string]any)["item"] == "現金股利" {
			section(b, 1)["rows"] = rows[:n-1]
		}
	}
	out["hasRecordedData"] = got["hasRecordedData"]
	return out
}

func keys[V any](b reports.Buckets[V]) []string {
	out := []string{}
	for name := range b.All() {
		out = append(out, name)
	}
	return out
}

func randomCalls(r *rand.Rand) (calls []nodeCall) {
	user := ""
	add := func(now time.Time, name string, run func(context.Context, *core.Deps, pgx.Tx) (any, error), args ...any) {
		calls = append(calls, nodeCall{name, now.UnixMilli(), args, user, run})
	}
	for _, c := range scenes {
		user = c.user
		times := []time.Time{c.at, c.at.Add(-time.Millisecond), c.at.AddDate(0, 0, 1), c.at.AddDate(0, -1, 0), c.at.AddDate(0, 3, 0)}
		zones := []string{"Asia/Taipei", "America/Los_Angeles", "UTC", c.zone}
		zones = slices.DeleteFunc(zones, func(z string) bool { return z == "" })
		day := func() string { return c.at.AddDate(0, 0, r.IntN(500)-430).Format(time.DateOnly) }
		for _, now := range times {
			add(now, "getFullMoonInfoBoardData", nil, c.user)
			for range 4 {
				id := auth.Identity{OwnerID: c.user, ActorID: pick(r, c.user, c.user, pick(r, scenes...).user), Timezone: pick(r, zones...)}
				month := pick(r, "", "", now.AddDate(0, -r.IntN(4), 0).Format("2006-01"), now.AddDate(0, 1, 0).Format("2006-01"), "0004-02", "0000-01", "9999-12")
				add(now, "computeDashboardPayload", func(ctx context.Context, d *core.Deps, tx pgx.Tx) (any, error) {
					out, err := load(ctx, tx, d.Now(), id, month)
					if err == nil {
						out.Preferences, err = usersettings.LoadDashboard(httptest.NewRequestWithContext(ctx, "GET", "/", nil), tx, id.ActorID)
					}
					return out, err
				}, map[string]string{"userId": id.OwnerID, "actorUserId": id.ActorID, "userTimezone": id.Timezone, "yearMonth": month})
			}
			for i := range 8 {
				o := reports.SummaryOptions{
					Type: pick(r, "", "expense", "expense", "income", "transfer_in", "看不懂"),
					From: pick(r, "", day(), day()), To: pick(r, "", day(), day(), "2026-0"),
				}
				zone := pick(r, "", "", pick(r, zones...))
				options := map[string]string{"type": o.Type, "from": o.From, "to": o.To}
				add(now, "getTransactionsSummary", func(ctx context.Context, d *core.Deps, tx pgx.Tx) (any, error) {
					out, err := reports.LoadSummary(ctx, tx, d.Now(), c.user, o, zone)
					return struct {
						reports.Summary
						Order [][]string `json:"order"`
					}{out, [][]string{keys(out.CatMap), keys(out.DailyMap), keys(out.MonthlyMap)}}, err
				}, c.user, options, zone)
				if i%2 == 1 {
					continue // 內部就是兩次 LoadSummary，核對一半就夠
				}
				add(now, "getIncomeExpenseSummaries", func(ctx context.Context, d *core.Deps, tx pgx.Tx) (any, error) {
					return reports.LoadIncomeExpense(ctx, tx, d.Now(), c.user, o.From, o.To, zone)
				}, c.user, map[string]string{"from": o.From, "to": o.To}, zone)
			}
		}
		add(c.at, "getStockPortfolioStatus", func(ctx context.Context, _ *core.Deps, tx pgx.Tx) (any, error) {
			return LoadPortfolio(ctx, tx, c.user)
		}, c.user)
	}
	return calls
}
