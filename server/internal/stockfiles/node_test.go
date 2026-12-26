package stockfiles

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"math/rand/v2"
	"os"
	"path/filepath"
	"reflect"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/noderef"
	"github.com/es94111/AssetPilot/server/internal/stocks"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

type nodeRequest struct {
	User   string `json:"user"`
	Method string `json:"method"`
	Path   string `json:"path"`
	Body   string `json:"body"`
}

type nodeResponse struct {
	Status int    `json:"status"`
	Type   string `json:"type"`
	Name   string `json:"name"`
	Body   []byte `json:"body"`
}

// runNode 讓現行 Node 路由在另一個內容相同的測試庫執行同一批請求。
func runNode(t *testing.T, s *store.Store, requests []nodeRequest) (out []nodeResponse) {
	t.Helper()
	in, err := json.Marshal(object{"now": testapi.Start.UnixMilli(), "requests": requests})
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithTimeout(t.Context(), 6*time.Minute)
	defer cancel()
	cmd := noderef.Command(t, ctx, "stock-files.mjs")
	cmd.Env = []string{
		"PATH=" + os.Getenv("PATH"), "NODE_ENV=test", "TZ=UTC", "DATABASE_URL=" + s.Pool.Config().ConnString(),
		"ENV_PATH=" + filepath.Join(t.TempDir(), ".env"), "JWT_SECRET=synthetic-only", "API_TOKEN_ENCRYPTION_KEY=synthetic-only",
		"ASSETPILOT_GO_JOBS=recurring,stock-recurring,stock-price", // 自動工作會打亂順序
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

// knownID 是測試資料裡的識別碼，都以同一段文字開頭，其餘的十六進位識別碼都是新產生的。
func knownID(n int) string { return fmt.Sprintf("5eed5eed%024x", n) }

// seedNode 建立各種舊資料：同名帳戶、只有代號的股票、小寫或空白的市場、沒有連結的合成買進、空白欄位。
func seedNode(t *testing.T, s *store.Store) {
	t.Helper()
	for _, user := range []string{"u", "other", "one", "ambiguous", "unmatched"} {
		seed(t, s, user)
	}
	for _, sql := range []string{
		`INSERT INTO accounts (id, user_id, name, category, account_type, icon) VALUES
			('sec2', 'u', '國泰證券', 'bank', NULL, NULL), ('chart', 'u', '圖示', '', 'securities', 'fa-chart-line'), ('dup1', 'u', '同名', 'bank', NULL, ''),
			('dup2', 'u', '同名', 'securities', NULL, ''), ('blank', 'u', '', NULL, NULL, NULL), ('one-broker', 'one', '證券', 'bank', '', '')`,
		`INSERT INTO stocks (id, user_id, symbol, market, name, currency, stock_type) VALUES
			('named', 'u', '0050', 'TW', '0050', 'TWD', NULL), ('lower', 'u', '2881', 'tw', '小寫市場', NULL, ''), ('null', 'u', '2882', 'TW', '沒有類型', NULL, NULL),
			('etf', 'u', '0056', 'TW', '高股息', 'TWD', 'etf'), ('old', 'u', '1101', 'TW', '=台泥', 'TWD', 'stock')`,
		`INSERT INTO stock_settings (user_id, fee_rate, fee_discount, fee_min_lot, fee_min_odd, sell_tax_rate_stock, sell_tax_rate_etf, sell_tax_rate_warrant, sell_tax_min, updated_at)
			VALUES ('u', 0.001425, 0.6, 20, 1, 0.003, 0.001, 0.001, 5, 1)`,
		// 舊版沒有連結的配股，每一筆都對得到。
		`INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend, stock_dividend_shares, account_id, note, created_at, reinvest, reinvest_shares, reinvest_price) VALUES
			('od1', 'u', 'old', '2025-07-01', 0, 10, NULL, NULL, 5, NULL, NULL, NULL), ('od2', 'u', 'old', '2025-08-01', 100.5, 3, 'gone', '-負號開頭', NULL, 0, 0, 0),
			('od3', 'u', 'old', '2025-08-02', 77, 0, '', '含"引號,和逗號', 5, 0, 0, 0), ('od4', 'u', 'lower', '2025-08-02', 88, NULL, 'blank', '', 5, 1, 2, 30.125),
			('od5', 'u', 'null', '2025-08-03', NULL, 1.5, 'u-bank', '', 5, 0, 0, 0), ('od6', 'u', 'u-us', '2025-08-04', 12.25, 0, 'u-bank', '', 5, 0, 0, 0),
			('a1', 'ambiguous', 'ambiguous-tw', '2025-07-01', 0, 10, '', '', 1, 0, 0, 0), ('a2', 'ambiguous', 'ambiguous-tw', '2025-07-01', 0, 10, '', '', 2, 0, 0, 0)`,
		`INSERT INTO stock_transactions (id, user_id, stock_id, date, type, shares, price, fee, tax, account_id, note, created_at, linked_dividend_id, realized_pl, tax_auto_calculated, day_trade) VALUES
			('ot1', 'u', 'old', '2025-07-01', 'buy', 10, 0, 0, 0, '', '[SYNTH] 股票股利配發', 1748000000000, '', 0, 1, 0), ('ot2', 'u', 'old', '2025-08-01', 'buy', 3.0004, 0, 0, 0, '', '股票股利配發 舊', NULL, NULL, 0, 1, 0),
			('ot3', 'u', 'old', '2025-06-01', 'buy', 1000, 38.5, 54, 0, 'u-sec', NULL, 1748000000000, '', NULL, NULL, NULL), ('ot4', 'u', 'old', '2025-06-01', 'sell', 100, 40, NULL, NULL, NULL, '@公式', NULL, NULL, 12.5, 0, 0),
			('ot5', 'u', 'lower', '2025-08-02', 'buy', 2, 30.125, 0, 0, NULL, '[DRIP] 股利再投資 | 每股 $30.125', 7, 'od4', 0, 1, 0), ('ot6', 'u', 'null', '2025-08-03', 'buy', 1.5, 0, 0, 0, '', '[SYNTH] 股票股利配發 ', 8, 'od5', 0, 1, 0),
			('ot7', 'u', 'null', '2025-08-03', 'buy', 1.5, 0, 0, 0, '', '[SYNTH] 股票股利配發 重複', 6, 'od5', 0, 1, 0), ('ot8', 'u', 'u-tw', '2025-06-02', 'buy', 0.0000001, 1234567.891, 0, 0, 'gone', '', 0, '', 0, 1, 0),
			('ot9', 'u', 'u-tw', '2025-06-02', 'sell', 1, 500, 1, 2, 'u-sec', '', 9, '', 0, 1, 1), ('ota', 'u', 'u-tw', '2025-06-02', 'buy', 5, 500, 1, 0, 'u-sec', '', 9, '', 0, 1, 0),
			('at1', 'ambiguous', 'ambiguous-tw', '2025-07-01', 'buy', 10, 0, 0, 0, '', '[SYNTH] 股票股利配發', 1, '', 0, 1, 0), ('at2', 'unmatched', 'unmatched-tw', '2025-07-01', 'buy', 10, 0, 0, 0, '', '股票股利配發', 1, '', 0, 1, 0)`,
		`INSERT INTO transactions (id, user_id, type, amount, date, account_id, note, created_at, updated_at) VALUES
			('in1', 'u', 'income', 100.505, '2025-08-01', 'u-bank', '股利入帳', 1, 1), ('in2', 'u', 'income', 77, '2025-08-02', 'u-sec', '1101', 1, 1), ('in3', 'u', 'income', 77, '2025-08-02', 'gone', '股利', 2, 2),
			('in4', 'u', 'income', 88, '2025-08-02', 'dup1', 'dividend', 1, 1), ('in5', 'u', 'income', 12.25, '2025-08-04', 'u-sec', '股利', 1, 1)`,
	} {
		testdb.Exec(t, s, sql)
	}
	testdb.Exec(t, s, `INSERT INTO stock_transactions (id, user_id, stock_id, date, type, shares, price) VALUES ($1, 'other', 'other-tw', '2026-01-05', 'buy', 1, 1)`, knownID(9))
}

// fixedImports 是逐條規則的案例。
var fixedImports = []nodeRequest{
	{"u", "POST", tradesPath, `{}`}, {"u", "POST", tradesPath, `[]`}, {"u", "POST", tradesPath, `壞掉`}, {"u", "POST", tradesPath, `{"rows":"abc"}`}, {"u", "POST", tradesPath, `{"rows":[]}`},
	{"u", "POST", dividendsPath, `{"rows":{}}`}, {"u", "POST", dividendsPath, `{"rows":[{}],"rows":[]}`},
	{"u", "POST", tradesPath, `{"rows":[` + strings.Repeat("1,", maxRows) + `1]}`}, {"u", "POST", dividendsPath, `{"rows":[` + strings.Repeat("1,", maxRows) + `1]}`},
	{"u", "POST", tradesPath, `{"rows":[null]}`}, {"u", "POST", dividendsPath, `{"rows":[{"date":"2026-03-01","symbol":"9999","stockDividend":1,"accountName":"銀行"},null]}`},
	{"u", "POST", tradesPath, `{"rows":["abc",1,true,[],{},["x"]]}`}, {"u", "POST", dividendsPath, `{"rows":["abc",1,true,[],{}]}`},
	{"u", "POST", tradesPath, `{"rows":[
		{"date":"2026-02-31","type":"buy","symbol":"2330","shares":1,"price":1},{"date":"2026/2/31","type":"buy","symbol":"2330","shares":1,"price":1},{"date":"20260301","type":"買進","symbol":" 2330 ","shares":"1e3","price":"0x10"},
		{"date":20260302,"type":"buy","symbol":2330,"shares":[5],"price":true},{"date":"2026-03-01","type":"其他","symbol":"2330","shares":1,"price":1},{"date":"2026-03-01","type":["buy"],"symbol":"2330","shares":2,"price":2},
		{"date":"2026-03-01","type":"buy","symbol":"台積電","shares":1,"price":1},{"date":"2026-03-01","type":"buy","symbol":"brk b","market":"us","shares":0.5,"price":"480.25"},{"date":"2026-03-01","type":"buy","symbol":"123456789","shares":1,"price":1},
		{"date":"2026-03-01","type":"buy","symbol":"2330","shares":1.5,"price":1},{"date":"2026-03-01","type":"buy","symbol":"AAPL","market":"US","shares":"-1","price":1},{"date":"2026-03-01","type":"buy","symbol":"2330","shares":"0","price":1},
		{"date":"2026-03-01","type":"buy","symbol":"2330","shares":0,"price":1},{"date":"2026-03-01","type":"buy","symbol":"2330","shares":1,"price":"Infinity"},{"date":"2026-03-01","type":"buy","symbol":"2330","shares":1,"price":"abc"},
		{"date":"2026-03-01","type":"buy","symbol":"2330","shares":1,"price":3,"fee":-1},{"date":"2026-03-01","type":"buy","symbol":"2330","shares":1,"price":3,"tax":"x"},{"date":"2026-03-01","type":"buy","symbol":"2330","shares":1,"price":3,"realizedPl":"Infinity"},
		{"date":"2026-03-01","type":"buy","symbol":"2330","shares":1,"price":3,"fee":" ","tax":7,"realized_pl":-5.5,"note":0},{"date":"2026-03-01","type":"buy","symbol":"2330","shares":1,"price":4,"note":" [SYNTH] 股票股利配發"},
		{"date":"2026-03-01","type":"buy","symbol":"2330","shares":1,"price":4,"note":"[DRIP] 股利再投資"},{"date":"2026-03-01","type":"sell","symbol":"2330","shares":1,"price":4,"note":"[DRIP] 股利再投資"},
		{"date":"2026-03-01","type":"buy","symbol":"2330","shares":1,"price":5,"accountName":"沒有這個帳戶"},{"date":"2026-03-01","type":"buy","symbol":"2330","shares":1,"price":5,"accountName":"同名"},{"date":"2026-03-01","type":"buy","symbol":"2330","shares":1,"price":5,"accountName":0},
		{"date":"2026-03-05","type":"buy","symbol":"0050","name":"元大台灣50","shares":1,"price":100},{"date":"2026-03-05","type":"sell","symbol":"0050","name":"再改一次","shares":1,"price":100},{"date":"2026-03-05","type":"buy","symbol":"2881","shares":1,"price":60},
		{"date":"2026-03-05","type":"sell","symbol":"6666","shares":2000,"price":50.5},{"date":"2026-03-05","type":"sell","symbol":"00999","name":"  ","shares":1000,"price":50.5},{"date":"2026-03-05","type":"sell","symbol":"030001P","shares":1000,"price":50.5},
		{"date":"2026-03-05","type":"sell","symbol":"6667","stockType":"etf","shares":1000,"price":50.5,"tax":""},{"date":"2026-03-05","type":"sell","symbol":"6668","shares":1000,"price":50.5,"tax":0},{"date":"2026-03-05","type":"sell","symbol":"6669","shares":1000,"price":50.5,"taxAutoCalculated":"否"},
		{"date":"2026-03-05","type":"sell","symbol":"MSFT","market":"US","name":"微軟","shares":0.25,"price":400}]}`},
	{"u", "POST", tradesPath, `{"rows":[
		{"date":"2026-04-02","type":"sell","symbol":"2330","shares":600,"price":101,"dayTrade":"是","accountName":"元大"},{"date":"2026-04-02","type":"buy","symbol":"2330","shares":1000,"price":100,"accountName":"元大"},
		{"date":"2026-04-02","type":"sell","symbol":"2330","shares":500,"price":102,"dayTrade":"是","accountName":"元大"},{"date":"2026-04-02","type":"sell","symbol":"2330","shares":500,"price":103,"accountName":"元大"},
		{"date":"2026-04-02","type":"sell","symbol":"2330","shares":400,"price":104,"accountName":"元大","現股當沖":"否"},{"date":"2026-04-02","type":"sell","symbol":"2330","shares":1,"price":105,"accountName":"元大"},
		{"date":"2026-04-02","type":"sell","symbol":"2330","shares":1,"price":106,"accountName":"銀行"},{"date":"2026-04-02","type":"sell","symbol":"2330","shares":1,"price":107,"dayTrade":"1","accountName":"銀行"},
		{"date":"2026-04-02","type":"sell","symbol":"2330","shares":1,"price":107,"dayTrade":"1"},{"date":"2026-04-02","type":"buy","symbol":"2330","shares":1,"price":107,"dayTrade":"1","accountName":"元大"},
		{"date":"2026-04-02","type":"sell","symbol":"0056","shares":1,"price":107,"dayTrade":"1","accountName":"元大"},{"date":"2026-04-02","type":"sell","symbol":"5555","shares":1,"price":107,"dayTrade":"1","accountName":"元大"},
		{"date":"2026-04-02","type":"sell","symbol":"5555","stockType":"etf","shares":1,"price":107,"dayTrade":"1","accountName":"元大"},{"date":"2026-04-02","type":"sell","symbol":"AAPL","market":"US","shares":1,"price":107,"dayTrade":"1","accountName":"元大"},
		{"date":"2026-04-31","type":"sell","symbol":"2330","shares":1,"price":107,"dayTrade":"1","accountName":"元大"},{"date":"2025-06-02","type":"sell","symbol":"2330","shares":3,"price":107,"accountName":"元大"},{"date":"2025-06-02","type":"sell","symbol":"2330","shares":2,"price":107,"accountName":"元大"},
		{"date":"2026-04-03","type":"sell","symbol":"2330","shares":1,"price":108,"dayTrade":"y","accountName":"同名"},{"date":"2026-04-03","type":"buy","symbol":"2330","shares":1,"price":108,"accountName":"同名"}]}`},
	// 錯誤依寫入的順序列出，每一筆都回報。
	{"u", "POST", tradesPath, `{"rows":[{"date":"b"},{"date":"B"},{"date":"é"},{"date":"2026-05-01"},{"date":"2026-5-1"},{"date":""},{"date":"_"},{"date":"台"},{"date":"2026-05-01","type":"buy"},{"date":"2026-04-01"}` + strings.Repeat(`,{"date":"z"}`, 60) + `]}`},
	{"u", "POST", dividendsPath, `{"rows":[
		{"date":"2026-02-31","symbol":"2330","cashDividend":"100","accountName":"銀行"},{"date":"2026/2/31","symbol":"2330","cashDividend":"100","accountName":"銀行"},{"date":"","symbol":"2330"},{"date":"2026-03-01","symbol":""},{"date":"2026-03-01","symbol":"台"},
		{"date":"2026-03-01","symbol":"2330","cashDividend":-1},{"date":"2026-03-01","symbol":"2330","cashDividend":"x"},{"date":"2026-03-01","symbol":"2330","stockDividend":"Infinity"},{"date":"2026-03-01","symbol":"2330","cashDividend":" ","stockDividend":0},
		{"date":"2026-03-01","symbol":"2330","cashDividend":5},{"date":"2026-03-01","symbol":"2330","cashDividend":6,"accountName":"沒有這個帳戶"},{"date":"2026-03-01","symbol":"2330","cashDividend":"7.0","accountName":"銀行"},
		{"date":"2026-03-02","symbol":"2330","cashDividend":1000,"accountName":"銀行","reinvest":"是"},{"date":"2026-03-02","symbol":"2330","cashDividend":1000,"accountName":"銀行","reinvest":"是","reinvestShares":1.5,"reinvestPrice":10},
		{"date":"2026-03-02","symbol":"2330","stockDividend":5,"accountName":"銀行","reinvest":"是","reinvestShares":1,"reinvestPrice":10},{"date":"2026-03-02","symbol":"2330","cashDividend":9.99,"accountName":"銀行","reinvest":"是","reinvestShares":1,"reinvestPrice":10},
		{"date":"2026-03-02","symbol":"8888","cashDividend":9.99,"accountName":"銀行","reinvest":"是","reinvestShares":1,"reinvestPrice":10},{"date":"2026-03-02","symbol":"2330","cashDividend":1001,"accountName":"銀行","reinvest":"否","reinvestShares":1,"reinvestPrice":10},
		{"date":"2026-03-03","symbol":"AAPL","market":"US","name":"蘋果","cashDividend":100,"stockDividend":0.125,"accountName":"元大","reinvest":true,"reinvestShares":"0.3","reinvestPrice":"250.5","note":"  兩種都有 "},
		{"date":"2026-03-03","symbol":"2330","stockDividend":7},{"date":"2026-03-03","symbol":"1101","stockDividend":7,"note":"沿用最近一次買進的帳戶"},{"date":"2026-03-03","symbol":"8889","stockDividend":7},{"date":"2026-03-03","symbol":"00888","name":"新ETF","stockDividend":7,"accountName":"元大"},
		{"date":"2026-03-04","symbol":"TSLA","market":" us ","stockType":"etf","cashDividend":1,"accountName":"元大"},{"date":"2026-03-04","symbol":"TSLA","market":"US","name":"特斯拉","cashDividend":2,"accountName":"元大"}]}`},
	{"one", "POST", dividendsPath, `{"rows":[{"date":"2026-03-03","symbol":"8889","stockDividend":7},{"date":"2026-03-04","symbol":"2330","stockDividend":7,"accountName":"沒有"},{"date":"2026-03-05","symbol":"8889","stockDividend":7}]}`},
	{"other", "POST", dividendsPath, `{"rows":[{"date":"2026-03-03","symbol":"8889","stockDividend":7},{"date":"2026-03-04","symbol":"2330","stockDividend":7,"accountName":"沒有"}]}`},
}

func fixedRequests() []nodeRequest {
	out := slices.Clone(fixedImports)
	for i := range out {
		out[i].Path += "/import"
	}
	return out
}

func randomRow(r *rand.Rand, dividend bool) object {
	row := object{"date": fmt.Sprintf("2026-%02d-%02d", 6+r.IntN(2), 1+r.IntN(4)), "symbol": pick(r, "2330", "2330", "0056", "3333", "1101"), "note": pick(r, "", "備註")}
	if r.IntN(4) == 0 {
		row["market"], row["symbol"] = "US", pick(r, "AAPL", "NVDA")
	}
	set := func(chance int, name string, values ...any) {
		if r.IntN(chance) == 0 {
			row[name] = pick(r, values...)
		}
	}
	times := []any{"", 1780000000000, "1780000000001", 1780000000002, 0, "-1", "1.5", "abc", nil}
	source := func() string { return knownID(r.IntN(200)) }
	set(2, pick(r, "accountName", "帳戶"), "元大", "元大", "銀行", "同名", "國泰證券", "沒有")
	set(9, pick(r, "date", "symbol", "type", "shares", "price", "cashDividend"), "", "bad", 1.5, nil, "2026/6/3")
	if dividend {
		set(1, "cashDividend", 0, "10", 99.5, 1000)
		set(2, "股票股利", "5", 2, 0.5)
		set(3, "reinvest", "是", true, "1")
		set(2, "reinvestShares", 1, "2", 0.25)
		set(2, "再投資價格", 5, "33.33")
		set(2, "stockDividendTxCreatedAt", times...)
		set(2, "再投資 FIFO 排序時間", times...)
		set(3, "stockDividendTxId", source(), source(), "短", strings.ToUpper(source()))
		set(3, "reinvestTxId", source(), row["stockDividendTxId"], nil)
		return row
	}
	set(1, "type", "buy", "買進", "sell", "賣出")
	set(1, "shares", 1, "2", 1000, 5)
	set(1, "成交價", 10, "33.33", 587)
	set(3, "fee", 0, "20", 1.5)
	set(3, "tax", 0, "3", "")
	set(4, "taxAutoCalculated", "否", "是", 0)
	set(3, "dayTrade", "是", "是", "否")
	set(2, pick(r, "createdAt", "FIFO 排序時間"), times...)
	set(2, pick(r, "transactionId", "FIFO 排序識別碼"), source(), source(), source(), "短", strings.ToUpper(source()))
	return row
}

// repeatedDividend 找出同一份檔案裡一樣的股利。Node 只匯入第一筆，Go 依筆數匯入，見 PARITY.md 與 TestSameDividendInTwoAccounts。
func repeatedDividend() func(any) bool {
	seen := map[string]bool{}
	return func(row any) bool {
		s, value := readSecurity(row), func(keys ...string) float64 {
			if v := cell(row, keys...); !blank(v) {
				return number(v)
			}
			return 0
		}
		hash := stocks.DividendHash(date(cell(row, "date", "日期")), s.symbol, value("cashDividend", "現金股利"), value("stockDividend", "股票股利"), s.market)
		defer func() { seen[hash] = true }()
		return seen[hash]
	}
}

func randomRequests(t *testing.T, r *rand.Rand) (out []nodeRequest) {
	for n := range 60 {
		dividend, path := n%2 == 1, tradesPath
		if dividend {
			path = dividendsPath
		}
		rows := make([]any, 1+r.IntN(40))
		for i := range rows {
			rows[i] = randomRow(r, dividend)
			if i > 0 && r.IntN(10) == 0 {
				rows[i] = rows[r.IntN(i)] // 檔案裡的重複資料
			}
		}
		if dividend {
			rows = slices.DeleteFunc(rows, repeatedDividend())
		}
		out = append(out, nodeRequest{"u", "POST", path + "/import", rowsBody(t, rows...)})
		if n%6 > 3 {
			out = append(out, nodeRequest{"u", "GET", path + "/export?format=" + pick(r, "csv", "xlsx", "bad") +
				pick(r, "", "&dateFrom=2026-06-02", "&dateFrom=2026-06-02&dateTo=2026-07-01", "&dateTo=2026/7/1"), ""})
		}
	}
	return out
}

func exportRequests() (out []nodeRequest) {
	for _, path := range []string{tradesPath, dividendsPath} {
		for _, user := range []string{"u", "one", "ambiguous", "unmatched"} {
			for _, format := range []string{"csv", "xlsx"} {
				out = append(out, nodeRequest{user, "GET", path + "/export?format=" + format, ""})
			}
		}
	}
	return out
}

var hex32 = regexp.MustCompile(`\b[0-9a-f]{32}\b`)

// columnText 是一列裡某一欄的內容，Excel 的數字只看值。沒有這一欄時是空字串。
func columnText(row, names []string, name string) string {
	i := slices.Index(names, name)
	if i < 0 || i >= len(row) {
		return ""
	}
	value, _, _ := strings.Cut(strings.TrimPrefix(row[i], "#"), " ")
	return value
}

// masked 把新產生的識別碼與時間換成固定的文字。清單的先後仍然要相同。
func masked(cells [][]string) [][]string {
	for i, name := range cells[0] {
		for _, row := range cells[1:] {
			if i >= len(row) {
				continue
			}
			switch {
			case name == "帳戶" && columnText(row, cells[0], "現金股利") == "0":
				row[i] = "" // Go 只有配股時也寫出帳戶，見 PARITY.md
			case strings.HasSuffix(name, "識別碼") && hex32.MatchString(row[i]) && !strings.HasPrefix(row[i], "5eed5eed"):
				row[i] = "新"
			case strings.HasSuffix(name, "時間"):
				value, format, _ := strings.Cut(strings.TrimPrefix(row[i], "#"), " ")
				n, _ := strconv.ParseFloat(value, 64)
				if n >= float64(testapi.Start.UnixMilli()) || (format != "" && n >= float64(testapi.Start.UnixMilli())/86_400_000+25_569) {
					row[i] = "新"
				}
			}
		}
	}
	settleTies(cells)
	for n, row := range cells { // 讀 Excel 時最後面的空白格子本來就不在，剛清空的也要拿掉
		for len(row) > 0 && row[len(row)-1] == "" {
			row = row[:len(row)-1]
		}
		cells[n] = row
	}
	return cells
}

// settleTies 整理同一天、排序時間也相同的交易。這時用識別碼排先後，而新產生的識別碼是隨機的，
// 所以只要有一筆是新的就不比較這幾筆的先後。
func settleTies(cells [][]string) {
	at, id := slices.Index(cells[0], "FIFO 排序時間"), slices.Index(cells[0], "FIFO 排序識別碼")
	if at < 0 {
		return
	}
	// 排序時沒有時間等於 0，Excel 的 25569 也是同一個時間。
	when := func(row []string) string {
		if value, _, _ := strings.Cut(row[at], " "); value != "0" && value != "#25569" {
			return row[at]
		}
		return ""
	}
	rows := cells[1:]
	for start := 0; start < len(rows); {
		end := start + 1
		for end < len(rows) && rows[end][0] == rows[start][0] && when(rows[end]) == when(rows[start]) {
			end++
		}
		group := rows[start:end]
		if group[0][at] != "新" && slices.ContainsFunc(group, func(row []string) bool { return row[id] == "新" }) {
			slices.SortFunc(group, slices.Compare)
		}
		start = end
	}
}

func dump(t *testing.T, s *store.Store) (out []string) {
	t.Helper()
	const fresh = 1782000000000 // 比這個晚的都是匯入時產生的
	for _, sql := range []string{
		`SELECT 'stock ' || (to_jsonb(s) - 'id' - 'updated_at')::text || COALESCE(updated_at::bigint > $1, false) FROM stocks s ORDER BY 1`,
		`SELECT 'trade ' || (to_jsonb(t) - 'id' - 'stock_id' - 'linked_dividend_id' - 'created_at')::text || CASE WHEN t.id LIKE '5EED%' OR t.id LIKE '5eed%' THEN t.id ELSE '' END ||
			CASE WHEN t.created_at > $1 THEN '新' ELSE COALESCE(t.created_at::text, 'NULL') END || concat(s.market, s.symbol) ||
			COALESCE((SELECT concat_ws('/', d.date, d.cash_dividend, d.stock_dividend_shares, d.note) FROM stock_dividends d WHERE d.id = t.linked_dividend_id), '[' || t.linked_dividend_id || ']', 'NULL')
			FROM stock_transactions t JOIN stocks s ON s.id = t.stock_id ORDER BY 1`,
		`SELECT 'dividend ' || (to_jsonb(d) - 'id' - 'stock_id' - 'created_at')::text || CASE WHEN d.created_at > $1 THEN '新' ELSE COALESCE(d.created_at::text, 'NULL') END || concat(s.market, s.symbol)
			FROM stock_dividends d JOIN stocks s ON s.id = d.stock_id ORDER BY 1`,
		// 股利匯出多了帳戶，檔案大小會不同。
		`SELECT 'audit ' || regexp_replace((to_jsonb(a) - 'id' - 'timestamp' - 'ip_address')::text, CASE a.action WHEN 'export_stock_dividends' THEN 'byteSize[^0-9]*[0-9]+' ELSE '^$' END, '') || ($1::bigint > 0) FROM data_operation_audit_log a ORDER BY 1`,
	} {
		rows, err := s.Pool.Query(t.Context(), sql, fresh)
		if err != nil {
			t.Fatal(err)
		}
		list, err := pgx.CollectRows(rows, pgx.RowTo[string])
		if err != nil {
			t.Fatal(err)
		}
		out = append(out, list...)
	}
	return out
}

// 同一批匯入與匯出，Go 與 Node 各在自己的資料庫執行，回應、檔案的每一格與最後的資料都要相同。
func TestFilesMatchNode(t *testing.T) {
	t.Parallel()
	const seedNumber = 20261224
	goDB, nodeDB := testdb.New(t), testdb.New(t)
	seedNode(t, goDB)
	seedNode(t, nodeDB)
	requests := slices.Concat(exportRequests(), fixedRequests(), randomRequests(t, rand.New(rand.NewPCG(seedNumber, 1))), exportRequests())
	want := runNode(t, nodeDB, requests)
	h := newAPI(t, goDB)
	reasons := map[string]int{}
	imported := 0
	for i, q := range requests {
		w := h.Do(q.User, q.Method, q.Path, q.Body)
		where := fmt.Sprintf("第 %d 個請求 %s %.600s", i, q.Path, q.Body)
		if w.Code != want[i].Status || w.Header().Get("Content-Disposition") != want[i].Name {
			t.Fatalf("%s\n得到 %d %s %.600s\n應為 %d %s %.600s", where, w.Code, w.Header().Get("Content-Disposition"), w.Body, want[i].Status, want[i].Name, want[i].Body)
		}
		if want[i].Name != "" {
			kind := w.Header().Get("Content-Type")
			got, expected := masked(table(t, kind, w.Body.Bytes())), masked(table(t, want[i].Type, want[i].Body))
			if kind != want[i].Type || len(got) != len(expected) {
				t.Fatalf("%s：%s %d 列，應為 %s %d 列", where, kind, len(got), want[i].Type, len(expected))
			}
			for n := range got {
				if !slices.Equal(got[n], expected[n]) {
					t.Fatalf("%s 第 %d 列\n得到 %q\n應為 %q", where, n, got[n], expected[n])
				}
			}
			continue
		}
		var got, expected map[string]any
		if err := json.Unmarshal(w.Body.Bytes(), &got); err != nil {
			t.Fatal(err)
		}
		if err := json.Unmarshal(want[i].Body, &expected); err != nil {
			t.Fatal(err)
		}
		if !reflect.DeepEqual(got, expected) {
			t.Fatalf("%s\n得到 %s\n應為 %s", where, w.Body, want[i].Body)
		}
		if n, ok := got["imported"].(float64); ok {
			imported += int(n)
			for _, e := range got["errors"].([]any) {
				reasons[regexp.MustCompile(`（.*）`).ReplaceAllString(e.(map[string]any)["reason"].(string), "")]++
			}
		}
	}
	for reason, n := range reasons {
		t.Logf("%4d %s", n, reason)
	}
	if imported < 500 || len(reasons) < 17 {
		t.Errorf("只匯入 %d 筆、比對到 %d 種錯誤，測試資料不足", imported, len(reasons))
	}
	got, expected := dump(t, goDB), dump(t, nodeDB)
	if len(got) != len(expected) {
		t.Errorf("Go 有 %d 列，Node 有 %d 列", len(got), len(expected))
	}
	for _, side := range []struct {
		name        string
		rows, other []string
	}{{"只在 Go", got, expected}, {"只在 Node", expected, got}} {
		left := map[string]int{}
		for _, row := range side.other {
			left[row]++
		}
		for _, row := range side.rows {
			if left[row]--; left[row] < 0 {
				t.Errorf("%s：%s", side.name, row)
			}
		}
	}
}
