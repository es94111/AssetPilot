package stockfiles

import (
	"context"
	"math"
	"regexp"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/quotes"
	"github.com/es94111/AssetPilot/server/internal/stocks"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// cell 回傳第一個有內容的欄位，都沒有時是空字串。0 與 false 算有內容。
// 資料列不是物件時每個欄位都當成沒有。
func cell(row any, keys ...string) any {
	fields, _ := row.(map[string]any)
	for _, key := range keys {
		if v := fields[key]; v != nil && v != "" {
			return v
		}
	}
	return ""
}

func hasColumn(row any, keys ...string) bool {
	fields, _ := row.(map[string]any)
	for _, key := range keys {
		if _, ok := fields[key]; ok {
			return true
		}
	}
	return false
}

// text 對應 String(v || "")，也用於 v || "" 再寫進文字欄位的值。
func text(v any) string {
	if !jsin.Truthy(v) {
		return ""
	}
	return jsin.Text(v)
}

// number 對應 Number(v)。陣列和 JavaScript 一樣先轉成文字，例如 [30] 是 30。
func number(v any) float64 {
	if list, ok := v.([]any); ok {
		return jsin.Number(jsin.Text(list))
	}
	return jsin.Number(v)
}

func blank(v any) bool { return jsin.Trim(jsin.Text(v)) == "" }

func finite(values ...float64) bool {
	for _, x := range values {
		if math.IsNaN(x) || math.IsInf(x, 0) {
			return false
		}
	}
	return true
}

// numeric 是寫進 NUMERIC 欄位的文字，和 Node 送給 PostgreSQL 的相同。
func numeric(x float64) string { return string(store.JSNumber(x)) }

func parseBool(v any, fallback bool) bool {
	switch strings.ToLower(jsin.Trim(text(v))) {
	case "":
		return fallback
	case "1", "true", "yes", "y", "是":
		return true
	}
	return false
}

// date 讀取日期，看不懂時是空字串。2 月 31 日會通過，見 audit.IsValidISO8601Date。
func date(v any) string {
	if s, ok := v.(string); ok && audit.IsValidISO8601Date(s) {
		return s
	}
	return usertime.NormalizeDate(text(v))
}

// createdAt 讀取先進先出的排序時間。keep 為 false 代表檔案沒有提供可用的值，要用現在的時間；
// 有這一欄但留白是匯出時就沒有時間，要存成 NULL 才能還原原本的順序。
func createdAt(row any, keys ...string) (at *int64, keep bool) {
	v := cell(row, keys...)
	if blank(v) {
		return nil, hasColumn(row, keys...)
	}
	if n, ok := safeInteger(v); ok {
		return &n, true
	}
	return nil, false
}

// safeInteger 對應 Number.isSafeInteger(Number(v)) 而且不是負數。
func safeInteger(v any) (int64, bool) {
	n := number(v)
	return int64(n), n >= 0 && n <= 1<<53-1 && n == math.Trunc(n)
}

// security 是一列資料裡的股票欄位，兩種匯入的規則相同。
type security struct{ market, symbol string }

func readSecurity(row any) security {
	market := stocks.NormalizeMarket(text(cell(row, "market", "市場")))
	return security{market, stocks.NormalizeSymbol(text(cell(row, "symbol", "股票代號")), market)}
}

func (s security) valid() bool { return s.symbol != "" && stocks.ValidSymbol(s.symbol, s.market) }

func (s security) incomplete() string {
	name := s.symbol
	if name == "" {
		name = "?"
	}
	return "略過不完整資料（" + name + "）"
}

// kind 是新股票的類型：檔案有寫就用檔案的，沒寫時台股依代號判斷。
func (s security) kind(row any) string {
	if v := text(cell(row, "stockType", "stock_type", "股票類型")); v != "" {
		return v
	}
	if s.market == stocks.TW {
		return quotes.InferStockType(s.symbol)
	}
	return "stock"
}

// newName 是新股票的名稱。
func newName(row any) string {
	if name := jsin.Trim(text(cell(row, "name", "股票名稱"))); name != "" {
		return name
	}
	return "（未命名）"
}

// betterName 判斷既有股票要不要改名：目前的名稱只是代號，而檔案有真正的名稱。
func betterName(row any, current, symbol string) (string, bool) {
	name := text(cell(row, "name", "股票名稱"))
	return name, current == symbol && name != "" && name != symbol
}

func loadStocks(ctx context.Context, q *dbq.Queries, ownerID string) (map[security]*dbq.StockFilesStocksRow, error) {
	rows, err := q.StockFilesStocks(ctx, ownerID)
	if err != nil {
		return nil, err
	}
	out := make(map[security]*dbq.StockFilesStocksRow, len(rows))
	for i := range rows {
		if key := (security{rows[i].Market, rows[i].Symbol}); out[key] == nil {
			out[key] = &rows[i]
		}
	}
	return out, nil
}

// accountNamed 找出第一個同名的帳戶，沒有時是空字串。
func accountNamed(accounts []dbq.StockFilesAccountsRow, name string, dayTrade bool) string {
	for _, a := range accounts {
		if a.Name == name && (a.DayTrade || !dayTrade) {
			return a.ID
		}
	}
	return ""
}

// sourceIDs 決定能不能沿用檔案裡的交易識別碼，對應 resolveImportedTransactionId。
// 同日同時間的交易用識別碼排先後，沿用才能還原一樣的成本。
type sourceIDs map[string]bool // 已經有人用的

var hexID = regexp.MustCompile(`^[a-fA-F0-9]{32}$`)

func sourceID(row any, keys []string) string {
	v := cell(row, keys...)
	id := jsin.Trim(jsin.Text(v))
	if !hexID.MatchString(id) {
		return ""
	}
	return id
}

func loadSourceIDs(ctx context.Context, q *dbq.Queries, rows []any, columns ...[]string) (sourceIDs, error) {
	ids := []string{}
	for _, row := range rows {
		for _, keys := range columns {
			if id := sourceID(row, keys); id != "" {
				ids = append(ids, id)
			}
		}
	}
	taken := sourceIDs{}
	if len(ids) == 0 {
		return taken, nil
	}
	found, err := q.StockFilesTakenIDs(ctx, ids)
	for _, id := range found {
		taken[id] = true
	}
	return taken, err
}

// take 回傳可以沿用的識別碼，不能沿用時是空字串。
func (s sourceIDs) take(row any, keys []string) string {
	id := sourceID(row, keys)
	if id == "" || s[id] {
		return ""
	}
	s[id] = true
	return id
}
