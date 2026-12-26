package stockfiles

import (
	"context"
	"errors"
	"slices"
	"strings"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/dividends"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/imports"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/stocks"
)

var (
	stockBuyIDKeys   = []string{"stockDividendTxId", "股票股利 FIFO 排序識別碼"}
	stockBuyTimeKeys = []string{"stockDividendTxCreatedAt", "股票股利 FIFO 排序時間"}
	dripIDKeys       = []string{"reinvestTxId", "再投資 FIFO 排序識別碼"}
	dripTimeKeys     = []string{"reinvestTxCreatedAt", "再投資 FIFO 排序時間"}
)

// dividendImport 是股利匯入。一筆股利最多連帶兩筆合成買進，所以逐列用 dividends.Insert 寫入。
type dividendImport struct {
	*job
	ctx      context.Context
	tx       pgx.Tx
	q        *dbq.Queries
	clock    *dividends.Clock
	stocks   map[security]*dbq.StockFilesStocksRow
	accounts []dbq.StockFilesAccountsRow
	brokers  []string          // 名稱或類型看起來是證券帳戶的，純股票股利沒寫帳戶時使用
	seen     map[string]int    // 內容 → 帳上還沒有對應到檔案的筆數
	exact    map[[2]string]int // 同上，內容再加上帳戶
	same     map[int]bool      // 帳上有內容與帳戶都相同的列
	ids      sourceIDs
}

// importDividends 對應 POST /api/stock-dividends/import，依檔案的先後處理。
func importDividends(ctx context.Context, tx pgx.Tx, j *job) error {
	v := &dividendImport{job: j, ctx: ctx, tx: tx, q: dbq.New(tx), clock: dividends.NewClock(j.d.NowMS), seen: map[string]int{}, exact: map[[2]string]int{}, same: map[int]bool{}}
	if err := v.load(); err != nil {
		return err
	}
	j.stage = imports.PhaseWriting
	if slices.Contains(j.rows, nil) {
		return errNullRow
	}
	// 先配帳戶也相同的，其他的才依筆數比對。否則帳上只有乙券商那一筆時，會略過檔案裡的甲券商，再多出一筆乙券商。
	for idx, row := range j.rows {
		if g := readGiven(row); g.valid() {
			hash := g.hash()
			if k := [2]string{hash, v.account(row)}; v.exact[k] > 0 {
				v.exact[k]--
				v.seen[hash]--
				v.same[idx] = true
			}
		}
	}
	for idx, row := range j.rows {
		reason, err := v.add(idx, row)
		if err != nil {
			return err
		}
		if reason != "" {
			j.reject(idx, reason)
		}
	}
	return nil
}

func (v *dividendImport) load() error {
	keys, err := v.q.StockFilesDividendKeys(v.ctx, v.ownerID)
	if err != nil {
		return err
	}
	for _, k := range keys {
		hash := stocks.DividendHash(k.Date, k.Symbol, k.CashDividend, k.StockDividendShares, k.Market)
		v.seen[hash]++
		v.exact[[2]string{hash, k.AccountID}]++
	}
	if v.stocks, err = loadStocks(v.ctx, v.q, v.ownerID); err != nil {
		return err
	}
	if v.accounts, err = v.q.StockFilesAccounts(v.ctx, v.ownerID); err != nil {
		return err
	}
	for _, a := range v.accounts {
		if a.Broker {
			v.brokers = append(v.brokers, a.ID)
		}
	}
	v.ids, err = loadSourceIDs(v.ctx, v.q, v.rows, stockBuyIDKeys, dripIDKeys)
	return err
}

// given 是一列股利的內容。
type given struct {
	security
	day          string // 看不懂時是空字串
	cash, shares float64
}

func readGiven(row any) given {
	return given{readSecurity(row), date(cell(row, "date", "日期")), dividendAmount(row, "cashDividend", "現金股利"), dividendAmount(row, "stockDividend", "股票股利")}
}

func dividendAmount(row any, keys ...string) float64 {
	raw := cell(row, keys...)
	if blank(raw) {
		return 0
	}
	return number(raw)
}

func (g given) valid() bool {
	return g.security.valid() && g.day != "" && finite(g.cash, g.shares) && g.cash >= 0 && g.shares >= 0
}

func (g given) hash() string {
	return stocks.DividendHash(g.day, g.symbol, g.cash, g.shares, g.market)
}

// account 是檔案寫的帳戶，沒有寫或找不到時是空字串。
func (v *dividendImport) account(row any) string {
	name := cell(row, "accountName", "帳戶")
	if !jsin.Truthy(name) {
		return ""
	}
	return accountNamed(v.accounts, jsin.Text(name), false)
}

// add 檢查並寫入一列，不合格時回傳原因。檢查順序和 Node 相同。
func (v *dividendImport) add(idx int, row any) (reason string, err error) {
	g := readGiven(row)
	s, day, cash, shares := g.security, g.day, g.cash, g.shares
	if !jsin.Truthy(cell(row, "date", "日期")) || !s.valid() {
		return s.incomplete(), nil
	}
	if day == "" {
		return "日期不存在，或格式不是 YYYY-MM-DD", nil
	}
	switch {
	case !finite(cash, shares) || cash < 0 || shares < 0:
		return "股利數值必須為有限且不可為負的數值", nil
	case cash == 0 && shares == 0:
		return "現金股利與股票股利至少填一項（" + s.symbol + " " + day + "）", nil
	} // 帳戶留白就照樣留白：帳戶刪除之後，匯出檔裡的股利沒有帳戶，仍然要能還原
	// 依筆數比對，和沒有識別碼的交易相同：放在兩家券商的同一檔股票會有兩筆一樣的股利，不能只還原一筆。
	if hash := g.hash(); v.same[idx] || v.seen[hash] > 0 {
		if !v.same[idx] {
			v.seen[hash]--
		}
		v.skipped++ // 重複的資料不算錯誤
		return "", nil
	}
	drip, err := stocks.ValidateDrip(stocks.DripInput{
		Reinvest: cell(row, "reinvest", "再投資"), CashDividend: cash, Market: s.market,
		ReinvestShares: dividendAmount(row, "reinvestShares", "再投資股數"), ReinvestPrice: dividendAmount(row, "reinvestPrice", "再投資價格"),
	})
	if invalid, ok := errors.AsType[stocks.InputError](err); ok {
		return string(invalid), nil
	}
	if err != nil {
		return "", err
	}

	accountID := v.account(row)
	stock := v.stocks[s]
	buyAccount := accountID
	if shares > 0 && buyAccount == "" {
		if stock != nil {
			if buyAccount, err = dividends.LastBuyAccount(v.ctx, v.tx, v.ownerID, stock.ID); err != nil {
				return "", err
			}
		}
		switch {
		case buyAccount != "" || len(v.brokers) == 0:
		case len(v.brokers) == 1:
			buyAccount = v.brokers[0]
		case cash > 0:
		default:
			return "純股票股利合成交易無法判定所屬帳戶，請於 CSV 帳戶欄位明示", nil
		}
	}
	if stock, err = v.ensureStock(s, row, stock); err != nil {
		return "", err
	}

	note := text(cell(row, "note", "備註"))
	record := dividends.Record{StockID: stock.ID, Date: day, Cash: cash, StockShares: shares, Drip: drip, Note: note}
	if accountID != "" {
		record.AccountID = &accountID
	}
	if shares > 0 {
		record.StockBuy = v.buy(row, stockBuyIDKeys, stockBuyTimeKeys, buyAccount, dividends.StockNotePrefix+" "+note)
	}
	if drip.Reinvest {
		record.DripBuy = v.buy(row, dripIDKeys, dripTimeKeys, accountID,
			jsin.Trim(strings.Join([]string{stocks.DripNotePrefix, "| 每股", "$" + numeric(drip.ReinvestPrice), note}, " ")))
	}
	if _, err := dividends.Insert(v.ctx, v.tx, v.ownerID, record, v.clock); err != nil {
		return "", err
	}
	v.imported++
	return "", nil
}

func (v *dividendImport) buy(row any, idKeys, timeKeys []string, accountID, note string) dividends.Buy {
	at, keep := createdAt(row, timeKeys...)
	return dividends.Buy{ID: v.ids.take(row, idKeys), AccountID: &accountID, Note: note, KeepTime: keep, CreatedAt: at}
}

func (v *dividendImport) ensureStock(s security, row any, stock *dbq.StockFilesStocksRow) (*dbq.StockFilesStocksRow, error) {
	if stock == nil {
		stock = &dbq.StockFilesStocksRow{ID: ids.New(), Symbol: s.symbol, Market: s.market, Name: newName(row), StockType: s.kind(row)}
		v.stocks[s] = stock
		return stock, v.q.StockFilesInsertStocks(v.ctx, dbq.StockFilesInsertStocksParams{
			UserID: v.ownerID, UpdatedAt: v.d.NowMS(), Ids: []string{stock.ID}, Symbols: []string{s.symbol}, Markets: []string{s.market},
			Names: []string{stock.Name}, StockTypes: []string{stock.StockType}, Currencies: []string{stocks.Currency(s.market)}, Prices: []string{"0"},
		})
	}
	name, ok := betterName(row, stock.Name, s.symbol)
	if !ok {
		return stock, nil
	}
	stock.Name = name
	return stock, v.q.StockFilesRenameStocks(v.ctx, dbq.StockFilesRenameStocksParams{UserID: v.ownerID, Ids: []string{stock.ID}, Names: []string{name}})
}
