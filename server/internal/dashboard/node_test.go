package dashboard

import (
	"bytes"
	"context"
	"encoding/json/v2"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"math/rand/v2"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/reports"
	"github.com/es94111/AssetPilot/server/internal/store"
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
	cmd := exec.CommandContext(ctx, "node", "--experimental-transform-types", "--import", "./tests/setup/register.mjs", "server/testdata/reports-dashboard.mjs")
	cmd.Dir = "../../.." // Node 從目前目錄尋找 lib/pgSyncWorker.cjs，找不到時會一直等待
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
	if got := testdb.One[string](t, s, closes); got != saved {
		t.Errorf("收盤價快取\n得到 %s\n應為 %s", got, saved)
	}
	if n := strings.Count(saved, "\n"); n < 20 {
		t.Errorf("只補抓了 %d 筆收盤價", n)
	}
}

func compareCalls(t *testing.T, s *store.Store, market map[string]string, calls []nodeCall, want []any, indexes []int) {
	now := time.Time{}
	d := &core.Deps{
		Env: config.FromMap(nil), Store: s, Log: slog.New(slog.NewTextHandler(t.Output(), nil)), Now: func() time.Time { return now },
		HTTP: &http.Client{Transport: marketStub{market}},
	}
	seen := map[string]int{}
	for _, i := range indexes {
		c := calls[i]
		now = time.UnixMilli(c.Now)
		var got any
		var err error
		if c.Name == "getFullMoonInfoBoardData" {
			got, err = reports.LoadInfoBoard(t.Context(), d, c.user)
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
		if lines := diff("", plain(t, got), want[i]); len(lines) > 0 {
			t.Errorf("第 %d 個 %s %v 在 %s\n%s", i, c.Name, c.Args, now.UTC().Format(time.RFC3339), strings.Join(lines[:min(len(lines), 8)], "\n"))
		}
		seen[c.Name]++
	}
	t.Logf("核對 %v", seen)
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
