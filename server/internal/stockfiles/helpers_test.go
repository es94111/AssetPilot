package stockfiles

import (
	"bytes"
	"encoding/csv"
	"encoding/json"
	"fmt"
	"strconv"
	"strings"
	"testing"

	"github.com/xuri/excelize/v2"

	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dividends"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/stocks"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const (
	tradesPath    = "/api/stock-transactions"
	dividendsPath = "/api/stock-dividends"
)

func newAPI(t testing.TB, s *store.Store, more ...func(*httpapi.Router, *core.Deps)) *testapi.API {
	return testapi.New(t, s, append([]func(*httpapi.Router, *core.Deps){func(rt *httpapi.Router, d *core.Deps) {
		d.Audit = audit.New(audit.Options{Store: s, Env: d.Env, Now: d.Now, Log: d.Log})
		Register(rt, d)
	}, stocks.RegisterTrades, dividends.Register}, more...)...)
}

type object = map[string]any

func rowsBody(t testing.TB, rows ...any) string {
	t.Helper()
	b, err := json.Marshal(object{"rows": rows})
	if err != nil {
		t.Fatal(err)
	}
	return string(b)
}

// seed 建立一位使用者的帳戶與股票。識別碼都以使用者開頭。
func seed(t testing.TB, s *store.Store, user string) {
	t.Helper()
	testdb.User(t, s, user)
	testdb.Exec(t, s, `INSERT INTO accounts (id, user_id, name, category, account_type, icon) VALUES
		($1 || '-sec', $1, '元大', 'securities', '證券帳戶', 'fa-wallet'), ($1 || '-bank', $1, '銀行', 'bank', '銀行', 'fa-wallet')`, user)
	testdb.Exec(t, s, `INSERT INTO stocks (id, user_id, symbol, market, name, currency, stock_type) VALUES
		($1 || '-tw', $1, '2330', 'TW', '台積電', 'TWD', 'stock'), ($1 || '-us', $1, 'AAPL', 'US', 'AAPL', 'USD', 'stock')`, user)
}

// table 把 CSV 或 Excel 讀成文字表格。Excel 的數字前面加上 #，才看得出型別。
func table(t testing.TB, kind string, body []byte) [][]string {
	t.Helper()
	if strings.HasPrefix(kind, "text/csv") {
		content, ok := bytes.CutPrefix(body, []byte("\ufeff"))
		if !ok {
			t.Fatal("CSV 沒有 BOM，Excel 會顯示亂碼")
		}
		rows, err := csv.NewReader(bytes.NewReader(content)).ReadAll()
		if err != nil {
			t.Fatal(err)
		}
		return rows
	}
	book, err := excelize.OpenReader(bytes.NewReader(body))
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
			cell, err := book.GetCellType("Data", at)
			if err != nil {
				t.Fatal(err)
			}
			if value == "" || cell == excelize.CellTypeInlineString || cell == excelize.CellTypeSharedString {
				continue
			}
			n, err := strconv.ParseFloat(value, 64)
			if err != nil {
				t.Fatalf("%s 不是數字：%q", at, value)
			}
			style, _ := book.GetCellStyle("Data", at)
			format, err := book.GetStyle(style)
			if err != nil {
				t.Fatal(err)
			}
			row[c] = fmt.Sprintf("#%v", n)
			if format.CustomNumFmt != nil {
				row[c] += " " + *format.CustomNumFmt
			}
		}
	}
	return rows
}

// toRows 把匯出的 CSV 變成匯入的內容，和畫面上匯入檔案的方式相同：以標題當欄位名稱。
func toRows(cells [][]string) []any {
	out := make([]any, 0, len(cells))
	for _, row := range cells[1:] {
		v := object{}
		for i, name := range cells[0] {
			v[name] = row[i]
		}
		out = append(out, v)
	}
	return out
}
