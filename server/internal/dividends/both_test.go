package dividends_test

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dashboard"
	"github.com/es94111/AssetPilot/server/internal/dividends"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/reports"
	"github.com/es94111/AssetPilot/server/internal/stockfiles"
	"github.com/es94111/AssetPilot/server/internal/stockperf"
	"github.com/es94111/AssetPilot/server/internal/stocks"
	"github.com/es94111/AssetPilot/server/internal/stocks/stockapi"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

type object = map[string]any

type request struct {
	User   string `json:"user"`
	Method string `json:"method"`
	Path   string `json:"path"`
	Body   string `json:"body"`
}

type response struct {
	Status int    `json:"status"`
	Text   string `json:"text"`
}

// answer 是假的證交所與 Yahoo，Go 與 Node 問同一個網址會得到同一個答案。
type answer func(address string) (status int, body string)

func (a answer) RoundTrip(r *http.Request) (*http.Response, error) {
	status, body := a(r.URL.String())
	return &http.Response{StatusCode: status, Header: http.Header{}, Body: io.NopCloser(strings.NewReader(body))}, nil
}

// goSite 登記股票的全部 API。
func goSite(t testing.TB, s *store.Store, market answer) *testapi.API {
	return testapi.New(t, s, func(rt *httpapi.Router, d *core.Deps) {
		d.Audit = audit.New(audit.Options{Store: s, Env: d.Env, Now: d.Now, Log: d.Log})
		d.HTTP = &http.Client{Transport: market}
		dividends.NoWait(d)
		stockfiles.Register(rt, d)
		stocks.RegisterTrades(rt, d)
		dividends.Register(rt, d)
		stockapi.Register(rt, d)
		dashboard.Register(rt, d)
		reports.Register(rt, d)
		stockperf.Register(rt, d)
	})
}

// node 讓現行 Node 路由在另一個內容相同的測試庫執行同一批請求。
func node(t testing.TB, s *store.Store, market answer, requests []request, mail ...string) (out []response) {
	t.Helper()
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		status, body := market(r.URL.Query().Get("url"))
		w.WriteHeader(status)
		_, _ = w.Write([]byte(body))
	}))
	defer server.Close()
	in, err := json.Marshal(object{"now": testapi.Start.UnixMilli(), "market": server.URL, "requests": requests, "mail": append([]string{}, mail...)})
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithTimeout(t.Context(), 5*time.Minute)
	defer cancel()
	cmd := exec.CommandContext(ctx, "node", "--experimental-transform-types", "--import", "./tests/setup/register.mjs", "server/testdata/stock-routes.mjs")
	cmd.Dir = "../../.."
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
	if err := json.Unmarshal(lines[len(lines)-1], &out); err != nil {
		t.Fatal(err)
	}
	return out
}

// payout 是一次除權息。shown 是清單上的金額，除權時和現金股利不同。
type payout struct{ symbol, date, kind, cash, per1000, shown string }

// exchange 是只有這些除權息的證交所與 Yahoo。AAPL 是美股，其他是台股。per1000 空白代表查不到除權明細。
func exchange(list ...payout) answer {
	reply := func(v any) (int, string) { b, _ := json.Marshal(v); return 200, string(b) }
	return func(address string) (int, string) {
		rows, events := [][]any{}, object{}
		for _, e := range list {
			at, _ := time.Parse(time.DateOnly, e.date)
			switch {
			case e.symbol == "AAPL":
				events[e.date] = object{"date": at.Unix() + 14*3600, "amount": json.Number(e.cash)}
			case strings.Contains(address, "startDate="+e.date[:4]):
				day := fmt.Sprintf("%d年%s月%s日", at.Year()-1911, e.date[5:7], e.date[8:])
				rows = append(rows, []any{day, e.symbol, "名稱", "1", "1", e.shown, e.kind, "", "", "", "", e.symbol + "," + e.date})
			case e.per1000 != "" && strings.Contains(address, "TWT49UDetail?response=json&STK_NO="+e.symbol+"&T1="+strings.ReplaceAll(e.date, "-", "")):
				return reply(object{"stat": "ok", "data": [][]any{{e.symbol, "名稱", e.cash, "", e.per1000}}})
			}
		}
		switch {
		case strings.Contains(address, "TWT49U?"):
			return reply(object{"stat": "OK", "data": rows})
		case strings.Contains(address, "chart/AAPL"):
			return reply(object{"chart": object{"result": []any{object{"events": object{"dividends": events}}}}})
		}
		return 404, ""
	}
}

// both 讓 Go 與 Node 各用一個內容相同的資料庫執行同一批請求，再用 look 看結果。look 回傳空字串代表正確。
func both(t *testing.T, market answer, seed func(s *store.Store), requests []request, look func(s *store.Store, answers []response) string) {
	t.Helper()
	goDB, nodeDB := testdb.New(t), testdb.New(t)
	for _, s := range []*store.Store{goDB, nodeDB} {
		testdb.User(t, s, "u")
		testdb.Exec(t, s, `INSERT INTO accounts (id, user_id, name, category, account_type) VALUES ('sec', 'u', '元大', 'securities', '證券帳戶')`)
		testdb.Exec(t, s, `INSERT INTO stocks (id, user_id, symbol, name, market, stock_type, currency, current_price) VALUES
			('tw', 'u', '2330', '台積電', 'TW', 'stock', 'TWD', 500), ('us', 'u', 'AAPL', 'Apple', 'US', 'stock', 'USD', 200)`)
		seed(s)
	}
	site := goSite(t, goDB, market)
	var answers []response
	for _, q := range requests {
		w := site.Do(q.User, q.Method, q.Path, q.Body)
		answers = append(answers, response{w.Code, w.Body.String()})
	}
	if wrong := look(goDB, answers); wrong != "" {
		t.Errorf("Go：%s", wrong)
	}
	if wrong := look(nodeDB, node(t, nodeDB, market, requests)); wrong != "" {
		t.Errorf("Node：%s", wrong)
	}
}

func trade(t testing.TB, s *store.Store, id, stock, date, kind string, shares, price float64) {
	t.Helper()
	testdb.Exec(t, s, `INSERT INTO stock_transactions (id, user_id, stock_id, date, type, shares, price, account_id, created_at, note)
		VALUES ($1, 'u', $2, $3, $4, $5, $6, 'sec', 1, '')`, id, stock, date, kind, shares, price)
}

func paidOut(t testing.TB, s *store.Store) string {
	t.Helper()
	return testdb.One[string](t, s, `SELECT COALESCE(string_agg(concat_ws(' ', date, trim_scale(cash_dividend), trim_scale(stock_dividend_shares)), ', ' ORDER BY date), '沒有') FROM stock_dividends`)
}
