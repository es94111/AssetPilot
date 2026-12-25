package dividends

import (
	"cmp"
	"encoding/json/jsontext"
	"encoding/json/v2"
	"errors"
	"fmt"
	"math"
	"net/http"
	"net/url"
	"regexp"
	"strconv"
	"strings"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

const maxBody = 10 << 20 // 和入口的上限相同

type handlers struct{ d *core.Deps }

// Register 登記股利紀錄與同步，群組名稱 stocks。匯入與匯出不在這裡。
func Register(rt *httpapi.Router, d *core.Deps) {
	h := handlers{d}
	rt.API("stocks", "GET /api/stock-dividends", d.Access.User(h.list))
	rt.API("stocks", "POST /api/stock-dividends", d.Access.LedgerWrite(h.create))
	rt.API("stocks", "PUT /api/stock-dividends/{id}", d.Access.LedgerWrite(h.update))
	rt.API("stocks", "DELETE /api/stock-dividends/{id}", d.Access.LedgerWrite(h.remove))
	rt.API("stocks", "POST /api/stock-dividends/batch-delete", d.Access.LedgerWrite(h.removeBatch))
	rt.API("stocks", "POST /api/stock-dividends/sync", d.Access.LedgerWrite(h.sync))

	apitoken.BindLedger(rt, d, "POST /api/stock-dividends/sync", h.sync, apitoken.InvestmentsWrite, apitoken.InvestmentsRead, apitoken.BatchWrite)
	apitoken.BindLedger(rt, d, "GET /api/stock-dividends", h.list, apitoken.InvestmentsRead)
	apitoken.BindLedger(rt, d, "POST /api/stock-dividends", h.create, apitoken.InvestmentsWrite)
	apitoken.BindLedger(rt, d, "PUT /api/stock-dividends/{id}", h.update, apitoken.InvestmentsWrite)
	apitoken.BindLedger(rt, d, "DELETE /api/stock-dividends/{id}", h.remove, apitoken.InvestmentsWrite)
	apitoken.BindLedger(rt, d, "POST /api/stock-dividends/batch-delete", h.removeBatch, apitoken.BatchWrite, apitoken.InvestmentsWrite)
}

func badRequest(message string) error { return httpapi.Reject(http.StatusBadRequest, message) }
func conflict(message string) error   { return httpapi.Reject(http.StatusConflict, message) }

func value[T any](p *T) (v T) {
	if p != nil {
		v = *p
	}
	return v
}

var strayPercent = regexp.MustCompile(`%[0-9A-Fa-f]{2}|%`)

// query 對應 new URL(request.url).searchParams，和 quoteapi 的同名函式相同。
// 標準庫會丟掉含有分號或錯誤 % 編碼的參數，篩選條件不見了，清單就會多出不該有的股利。
func query(r *http.Request) url.Values {
	raw := strayPercent.ReplaceAllStringFunc(strings.ReplaceAll(r.URL.RawQuery, ";", "%3B"), func(s string) string {
		if s == "%" {
			return "%25"
		}
		return s
	})
	values, _ := url.ParseQuery(raw)
	return values
}

// 欄位名稱只能從這裡選，不把使用者輸入放進 SQL。
var sorts = map[string]string{"date": "sd.date", "symbol": "s.symbol", "cash_dividend": "sd.cash_dividend"}

type page struct {
	Data       []jsontext.Value `json:"data"`
	Total      int64            `json:"total"`
	Page       int64            `json:"page"`
	TotalPages int64            `json:"totalPages"`
}

func (h handlers) list(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	params := query(r)
	where, args := "WHERE sd.user_id = $1", []any{id.OwnerID}
	filter := func(condition, value string) {
		args = append(args, value)
		where += fmt.Sprintf(" AND %s $%d", condition, len(args))
	}
	if v := params.Get("stockId"); v != "" {
		filter("sd.stock_id =", v)
	}
	// 看不懂的日期會變成空字串：dateFrom 等於不篩選，dateTo 則查不到任何資料。和 Node 相同。
	if v := params.Get("dateFrom"); v != "" {
		filter("sd.date >=", usertime.NormalizeDate(v))
	}
	if v := params.Get("dateTo"); v != "" {
		filter("sd.date <=", usertime.NormalizeDate(v))
	}
	direction := "DESC"
	if params.Get("sortDir") == "asc" {
		direction = "ASC"
	}
	// 同一天常有好幾檔除息，要有固定的順序，換頁時才不會重複或漏掉。
	sql := `SELECT sd.*, s.symbol, s.name AS stock_name, s.market, s.currency
		FROM stock_dividends sd LEFT JOIN stocks s ON sd.stock_id = s.id AND s.user_id = sd.user_id ` + where +
		" ORDER BY " + cmp.Or(sorts[params.Get("sortBy")], "sd.date") + " " + direction + ", sd.created_at DESC, sd.id DESC"

	collect := func(sql string, args ...any) ([]jsontext.Value, error) {
		rows, err := h.d.Store.Pool.Query(r.Context(), sql, args...)
		if err != nil {
			return nil, err
		}
		return pgx.CollectRows(rows, rowJSON)
	}
	if params.Get("page") == "" || params.Get("pageSize") == "" {
		rows, err := collect(sql, args...)
		if err != nil {
			return nil, err
		}
		return httpapi.JSON(http.StatusOK, rows)
	}
	number, size := parseInt(params.Get("page")), min(9999, parseInt(params.Get("pageSize")))
	number, size = max(1, number), max(1, size)
	offset := (number - 1) * size
	if math.IsNaN(offset) || offset >= math.MaxInt64 {
		return nil, errors.New("分頁參數超出範圍或不是數字") // Node 把 NaN 或過大的數字送進資料庫，一樣得到 500
	}
	out := page{Page: int64(number)}
	if err := h.d.Store.Pool.QueryRow(r.Context(), "SELECT count(*) FROM stock_dividends sd "+where, args...).Scan(&out.Total); err != nil {
		return nil, err
	}
	out.TotalPages = (out.Total + int64(size) - 1) / int64(size)
	sql += fmt.Sprintf(" LIMIT $%d OFFSET $%d", len(args)+1, len(args)+2)
	var err error
	if out.Data, err = collect(sql, append(args, int64(size), int64(offset))...); err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, out)
}

// rowJSON 把整列資料依查詢的欄位順序寫成 JSON 物件。
func rowJSON(row pgx.CollectableRow) (jsontext.Value, error) {
	values, err := store.RowMap(row)
	if err != nil {
		return nil, err
	}
	out := jsontext.Value("{")
	for i, f := range row.FieldDescriptions() {
		if i > 0 {
			out = append(out, ',')
		}
		if out, err = jsontext.AppendQuote(out, f.Name); err != nil {
			return nil, err
		}
		b, err := json.Marshal(values[f.Name])
		if err != nil {
			return nil, err
		}
		out = append(append(out, ':'), b...)
	}
	return append(out, '}'), nil
}

var leadingInteger = regexp.MustCompile(`^[+-]?\d+`)

// parseInt 對應 parseInt(value, 10)，不是數字開頭時是 NaN，太大時是無限大。
func parseInt(value string) float64 {
	n, err := strconv.ParseFloat(leadingInteger.FindString(jsin.Trim(value)), 64)
	if err != nil && !math.IsInf(n, 0) {
		return math.NaN()
	}
	return n
}
