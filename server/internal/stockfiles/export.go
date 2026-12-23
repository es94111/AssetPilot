package stockfiles

import (
	"context"
	"net/http"
	"strconv"
	"strings"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/export"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/stocks"
	"github.com/es94111/AssetPilot/server/internal/store"
)

// checkLegacy 確認舊版的股票股利合成買進都能對到股利。對不到的買進不會出現在任何一份匯出檔，
// 還原後會少掉那些股票，所以先擋下來。
func (h handlers) checkLegacy(ctx context.Context, ownerID string) error {
	db := h.d.Store.Pool
	ids, err := dbq.New(db).StockFilesLegacyStocks(ctx, ownerID)
	if err != nil {
		return err
	}
	for _, id := range ids {
		bad, err := stocks.HasUnmatchedLegacyDividends(ctx, db, ownerID, id)
		if err == nil && !bad {
			bad, err = stocks.HasAmbiguousLegacyDividends(ctx, db, ownerID, id)
		}
		if err != nil {
			return err
		}
		if bad {
			return httpapi.Reject(http.StatusConflict, "存在無法安全配對的舊版股票股利合成交易，請先透過股利紀錄整理後再匯出")
		}
	}
	return nil
}

// report 是一份匯出。CSV 與 Excel 的順序相同，都是日期、建立時間、識別碼由新到舊。
type report[T any] struct {
	file   export.File
	base   string // 以 WHERE 條件結尾，$1 是資料擁有者
	alias  string // 主要資料表在 SQL 裡的名稱
	cursor func(T) []any
	cells  func(T) []any
	// all 一次讀完全部資料，留 nil 時分頁讀取。sql 已經加上排序。
	all func(ctx context.Context, sql string, args []any) ([]T, error)
}

func respond[T any](h handlers, r *http.Request, id auth.Identity, p report[T]) (*httpapi.Response, error) {
	if err := h.checkLegacy(r.Context(), id.OwnerID); err != nil {
		return nil, err
	}
	args := []any{id.OwnerID}
	var dates [2]string
	for i, bound := range [][2]string{{"dateFrom", ">="}, {"dateTo", "<="}} {
		if v := apitoken.QueryValues(r, bound[0]); len(v) > 0 {
			dates[i] = v[0]
		}
		if audit.IsValidISO8601Date(dates[i]) { // 格式不對的日期直接忽略，但稽核仍照原樣記錄
			args = append(args, dates[i])
			p.base += " AND " + p.alias + ".date " + bound[1] + " $" + strconv.Itoa(len(args))
		}
	}
	order := []string{p.alias + ".date", "COALESCE(" + p.alias + ".created_at, 0)", p.alias + ".id"}
	rows := store.KeysetPages(r.Context(), h.d.Store.Pool, p.base, args, store.Keyset[T]{
		Columns: order, OrderBy: order, Desc: true, Row: pgx.RowToStructByPos[T], Cursor: p.cursor,
	})
	if p.all != nil {
		list, err := p.all(r.Context(), p.base+" ORDER BY "+strings.Join(order, " DESC, ")+" DESC", args)
		if err != nil {
			return nil, err
		}
		rows = func(yield func(T, error) bool) {
			for _, row := range list {
				if !yield(row, nil) {
					return
				}
			}
		}
	}
	p.file.Range = &dates
	p.file.Rows = func(yield func([]any, error) bool) {
		for row, err := range rows {
			if err != nil {
				yield(nil, err)
				return
			}
			if !yield(p.cells(row), nil) {
				return
			}
		}
	}
	id.IsAdmin = false // 管理員匯出股票資料時，Node 的稽核角色也是 user
	return export.Respond(r, h.d, id, p.file)
}

// or 對應 value || fallback，NULL、空字串與 0 都改用 fallback。
func or[T comparable](v *T, fallback any) any {
	var zero T
	if v == nil || *v == zero {
		return fallback
	}
	return *v
}

func yesNo(yes bool) string {
	if yes {
		return "是"
	}
	return "否"
}

func is(v *int64, want int64) bool { return v != nil && *v == want }

type tradeExport struct {
	ID, Date, Type          string
	Shares, Price           float64
	Fee, Tax, Realized      *float64
	AutoTax, DayTrade       *int64
	CreatedAt               *int64
	Note                    *string
	Symbol                  string
	Market, Name, StockType *string
	Currency, Account       *string
	Cursor                  int64
}

func (v tradeExport) cells() []any {
	kind := "賣出"
	if v.Type == "buy" {
		kind = "買進"
	}
	var created any = ""
	if v.CreatedAt != nil {
		created = *v.CreatedAt
	}
	return []any{
		v.Date, or(v.Market, "TW"), v.Symbol, or(v.Name, ""), or(v.StockType, "stock"), or(v.Currency, "TWD"), kind, v.Shares, v.Price,
		or(v.Fee, 0), or(v.Tax, 0), or(v.Realized, 0), yesNo(v.AutoTax != nil && *v.AutoTax != 0), yesNo(is(v.DayTrade, 1)),
		or(v.Account, ""), or(v.Note, ""), created, v.ID,
	}
}

// exportTrades 對應 GET /api/stock-transactions/export。
//
// 股利的合成買進由股利匯出負責，匯入股利時會重新產生。放在這裡會讓兩份檔案都匯入的人多出一份。
func (h handlers) exportTrades(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	return respond(h, r, id, report[tradeExport]{
		alias: "st",
		base: `SELECT st.id, st.date, st.type, st.shares, st.price, st.fee, st.tax, st.realized_pl, st.tax_auto_calculated, st.day_trade, st.created_at,
			st.note, s.symbol, s.market, s.name, s.stock_type, s.currency, a.name, COALESCE(st.created_at, 0)
			FROM stock_transactions st
			JOIN stocks s ON st.stock_id = s.id AND s.user_id = st.user_id
			LEFT JOIN accounts a ON st.account_id = a.id AND a.user_id = st.user_id
			WHERE st.user_id = $1 AND NOT (st.type = 'buy' AND (
				COALESCE(st.linked_dividend_id, '') <> ''
				OR COALESCE(st.note, '') LIKE '[SYNTH] 股票股利%'
				OR COALESCE(st.note, '') LIKE '股票股利配發%'
				OR COALESCE(st.note, '') LIKE '[DRIP] 股利再投資%'))`,
		cursor: func(v tradeExport) []any { return []any{v.Date, v.Cursor, v.ID} },
		cells:  tradeExport.cells,
		file: export.File{Name: "stock-transactions", Action: "export_stock_transactions", Columns: []export.Column{
			{Header: "日期", Kind: export.Date}, {Header: "市場"}, {Header: "股票代號"}, {Header: "股票名稱"}, {Header: "股票類型"}, {Header: "幣別"},
			{Header: "類型"}, {Header: "股數", Kind: export.Number, Format: "#,##0.####"}, {Header: "成交價", Kind: export.Number},
			{Header: "手續費", Kind: export.Number}, {Header: "交易稅", Kind: export.Number}, {Header: "已實現損益", Kind: export.Number},
			{Header: "稅額自動計算"}, {Header: "現股當沖"}, {Header: "帳戶"}, {Header: "備註"},
			{Header: "FIFO 排序時間", Kind: export.DateTime}, {Header: "FIFO 排序識別碼"},
		}},
	})
}

type dividendExport struct {
	ID, Date                string
	Cash, Shares            *float64
	Note                    *string
	Reinvest                *int64
	DripShares, DripPrice   *float64
	Symbol                  string
	Market, Name, StockType *string
	Currency, Account       *string

	stock, drip source
}

// source 是合成買進的識別碼與排序時間，沒有這筆買進時是空的。
type source struct {
	id string
	at *int64
}

func (v dividendExport) cells() []any {
	at := func(ms *int64) any {
		if ms == nil {
			return ""
		}
		return *ms
	}
	return []any{
		v.Date, or(v.Market, "TW"), v.Symbol, or(v.Name, ""), or(v.StockType, "stock"), or(v.Currency, "TWD"), or(v.Cash, 0), or(v.Shares, 0),
		yesNo(is(v.Reinvest, 1)), or(v.DripShares, 0), or(v.DripPrice, 0), at(v.stock.at), at(v.drip.at), v.stock.id, v.drip.id,
		or(v.Account, ""), or(v.Note, ""),
	}
}

// exportDividends 對應 GET /api/stock-dividends/export。合成買進的排序時間與識別碼一起匯出，
// 再匯入時才能還原同日交易的先後與成本。
func (h handlers) exportDividends(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	return respond(h, r, id, report[dividendExport]{
		alias: "sd",
		base: `SELECT sd.id, sd.date, sd.cash_dividend, sd.stock_dividend_shares, sd.note, sd.reinvest, sd.reinvest_shares, sd.reinvest_price,
				s.symbol, s.market, s.name, s.stock_type, s.currency,
				CASE WHEN sd.cash_dividend > 0 THEN COALESCE(NULLIF(a.name, ''), income.account_name, '') ELSE '' END
			FROM stock_dividends sd
			JOIN stocks s ON sd.stock_id = s.id AND s.user_id = sd.user_id
			LEFT JOIN accounts a ON sd.account_id = a.id AND a.user_id = sd.user_id
			LEFT JOIN LATERAL (
				-- 舊資料沒有記下帳戶時，用同一天金額相同的股利收入推測。
				SELECT ma.name AS account_name FROM transactions t
				LEFT JOIN accounts ma ON ma.id = t.account_id AND ma.user_id = t.user_id
				WHERE sd.cash_dividend > 0 AND NULLIF(a.name, '') IS NULL
					AND t.user_id = sd.user_id AND t.date = sd.date AND t.type = 'income' AND ABS(t.amount - sd.cash_dividend) < 0.01
					AND (t.note LIKE '%股利%' OR t.note LIKE '%dividend%' OR t.note LIKE '%' || s.symbol || '%')
				ORDER BY t.created_at DESC, t.id DESC LIMIT 1
			) income ON TRUE
			WHERE sd.user_id = $1`,
		all: func(ctx context.Context, sql string, args []any) (list []dividendExport, err error) {
			err = h.d.Store.ReadSnapshot(ctx, func(tx pgx.Tx) error {
				list, err = loadDividends(ctx, tx, id.OwnerID, sql, args)
				return err
			})
			return list, err
		},
		cells: dividendExport.cells,
		file: export.File{Name: "stock-dividends", Action: "export_stock_dividends", Columns: []export.Column{
			{Header: "日期", Kind: export.Date}, {Header: "市場"}, {Header: "股票代號"}, {Header: "股票名稱"}, {Header: "股票類型"}, {Header: "幣別"},
			{Header: "現金股利", Kind: export.Number}, {Header: "股票股利", Kind: export.Number, Format: "#,##0.####"}, {Header: "再投資"},
			{Header: "再投資股數", Kind: export.Number, Format: "#,##0.####"}, {Header: "再投資價格", Kind: export.Number},
			{Header: "股票股利 FIFO 排序時間", Kind: export.DateTime}, {Header: "再投資 FIFO 排序時間", Kind: export.DateTime},
			{Header: "股票股利 FIFO 排序識別碼"}, {Header: "再投資 FIFO 排序識別碼"}, {Header: "帳戶"}, {Header: "備註"},
		}},
	})
}

// loadDividends 讀取股利和它們的合成買進，兩者要來自同一個時間點。
//
// Node 對每一筆股利各查五次合成買進，資料庫每次都要掃過所有交易，一萬筆要很久。
// 這裡一次讀出全部買進再配對，選中的是同一筆：有連結的優先，沒有連結才找舊資料。
func loadDividends(ctx context.Context, tx pgx.Tx, ownerID, sql string, args []any) ([]dividendExport, error) {
	q := dbq.New(tx)
	stockBuys, drips := map[string]source{}, map[string]source{}
	first := func(buys map[string]source, dividendID, id string, at *int64) {
		if _, ok := buys[dividendID]; !ok {
			buys[dividendID] = source{id, at}
		}
	}
	linked, err := q.StockFilesLinkedBuys(ctx, ownerID)
	if err != nil {
		return nil, err
	}
	for _, b := range linked {
		if b.Stock {
			first(stockBuys, b.DividendID, b.ID, b.CreatedAt)
		}
		if b.Drip {
			first(drips, b.DividendID, b.ID, b.CreatedAt)
		}
	}
	old, err := q.StockFilesLegacyStocks(ctx, ownerID)
	if err != nil {
		return nil, err
	}
	if len(old) > 0 {
		buys, err := q.StockFilesLegacyBuys(ctx, dbq.StockFilesLegacyBuysParams{UserID: ownerID, StockIds: old})
		if err != nil {
			return nil, err
		}
		for _, b := range buys {
			first(stockBuys, b.DividendID, b.ID, b.CreatedAt)
		}
	}
	rows, err := tx.Query(ctx, sql, args...)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, func(row pgx.CollectableRow) (dividendExport, error) {
		var v dividendExport
		err := row.Scan(&v.ID, &v.Date, &v.Cash, &v.Shares, &v.Note, &v.Reinvest, &v.DripShares, &v.DripPrice,
			&v.Symbol, &v.Market, &v.Name, &v.StockType, &v.Currency, &v.Account)
		v.stock, v.drip = stockBuys[v.ID], drips[v.ID]
		return v, err
	})
}
