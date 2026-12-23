package stockfiles

import (
	"cmp"
	"context"
	"slices"
	"strconv"
	"strings"

	"github.com/jackc/pgx/v5"
	"golang.org/x/text/collate"
	"golang.org/x/text/language"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/dividends"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/imports"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/stocks"
)

var (
	tradeTimeKeys = []string{"createdAt", "created_at", "FIFO 排序時間"}
	tradeIDKeys   = []string{"transactionId", "transaction_id", "交易 ID", "FIFO 排序識別碼"}
)

// tradeImport 是股票交易匯入。寫入先累積在 pending，滿一批、或檢查需要看到前面的列時才送出。
type tradeImport struct {
	*job
	ctx      context.Context
	tx       pgx.Tx
	q        *dbq.Queries
	clock    *dividends.Clock
	settings stocks.Settings
	stocks   map[security]*dbq.StockFilesStocksRow
	accounts []dbq.StockFilesAccountsRow
	seen     tradeDuplicates
	marked   map[dbq.StockFilesDayTradeDaysRow]bool // 有當沖賣出的股票、日期與帳戶

	newStocks []newStock
	renamed   []*dbq.StockFilesStocksRow
	pending   []tradeRow
}

type newStock struct {
	*dbq.StockFilesStocksRow
	price float64
}

type tradeRow struct {
	id, stockID, kind, date, accountID, note, createdAt string
	shares, price, fee, tax, realized                   float64
	autoTax, dayTrade                                   int64
}

// importTrades 對應 POST /api/stock-transactions/import。
func importTrades(ctx context.Context, tx pgx.Tx, j *job) error {
	t := &tradeImport{
		job: j, ctx: ctx, tx: tx, q: dbq.New(tx), clock: dividends.NewClock(j.d.NowMS),
		marked: map[dbq.StockFilesDayTradeDaysRow]bool{},
	}
	if err := t.load(); err != nil {
		return err
	}
	j.stage = imports.PhaseWriting
	if slices.Contains(j.rows, nil) {
		return errNullRow
	}
	for _, idx := range tradeOrder(j.rows) {
		if err := t.add(idx, j.rows[idx]); err != nil {
			return err
		}
		if len(t.pending) >= batchSize {
			if err := t.flush(); err != nil {
				return err
			}
		}
	}
	return t.flush()
}

func (t *tradeImport) load() error {
	keys, err := t.q.StockFilesTradeKeys(t.ctx, t.ownerID)
	if err != nil {
		return err
	}
	taken, err := loadSourceIDs(t.ctx, t.q, t.rows, tradeIDKeys)
	if err != nil {
		return err
	}
	existing := make([]importedTrade, len(keys))
	for i, k := range keys {
		existing[i] = importedTrade{k.ID, stocks.TransactionHash(k.Date, k.Symbol, k.Type, k.Shares, k.Price, k.AccountID, k.Market)}
	}
	// taken 就是檔案裡已經有人用的識別碼，不在裡面的既有交易一定沒有出現在檔案裡。
	t.seen = newTradeDuplicates(existing, taken)
	if t.settings, err = stocks.LoadSettings(t.ctx, t.tx, t.ownerID); err != nil {
		return err
	}
	if t.stocks, err = loadStocks(t.ctx, t.q, t.ownerID); err != nil {
		return err
	}
	if t.accounts, err = t.q.StockFilesAccounts(t.ctx, t.ownerID); err != nil {
		return err
	}
	days, err := t.q.StockFilesDayTradeDays(t.ctx, t.ownerID)
	if err != nil {
		return err
	}
	for _, day := range days {
		t.marked[day] = true
	}
	return nil
}

// tradeOrder 決定寫入的順序：日期、買進在前、排序時間、識別碼、檔案裡的先後。
// 當沖要先看到同一天的買進，所以不能照檔案順序。錯誤也依這個順序列出。
func tradeOrder(rows []any) []int {
	type key struct {
		idx      int
		date, id string
		sell     bool
		created  int64
		untimed  bool
	}
	keys := make([]key, len(rows))
	for i, row := range rows {
		raw := cell(row, "date", "日期")
		k := key{idx: i, date: date(raw), id: text(cell(row, tradeIDKeys...))}
		if k.date == "" {
			k.date = text(raw)
		}
		k.sell = tradeType(cell(row, "type", "類型")) != "buy"
		created, ok := safeInteger(cell(row, tradeTimeKeys...))
		if k.untimed = !ok || cell(row, tradeTimeKeys...) == ""; !k.untimed {
			k.created = created
		}
		keys[i] = k
	}
	compare := localeCompare()
	slices.SortFunc(keys, func(a, b key) int {
		return cmp.Or(compare(a.date, b.date), compareBool(a.sell, b.sell), compareBool(a.untimed, b.untimed),
			cmp.Compare(a.created, b.created), compare(a.id, b.id), cmp.Compare(a.idx, b.idx))
	})
	order := make([]int, len(keys))
	for i, k := range keys {
		order[i] = k.idx
	}
	return order
}

func compareBool(a, b bool) int {
	switch {
	case a == b:
		return 0
	case b:
		return -1
	}
	return 1
}

// localeCompare 對應 String.prototype.localeCompare。日期與小寫十六進位識別碼直接比較位元組，結果相同但快很多。
func localeCompare() func(a, b string) int {
	var c *collate.Collator
	plain := func(s string) bool {
		return strings.IndexFunc(s, func(r rune) bool { return (r < '0' || r > '9') && (r < 'a' || r > 'z') && r != '-' }) < 0
	}
	return func(a, b string) int {
		if a == b {
			return 0
		}
		if plain(a) && plain(b) {
			return strings.Compare(a, b)
		}
		if c == nil {
			c = collate.New(language.AmericanEnglish)
		}
		return c.CompareString(a, b)
	}
}

// add 檢查一列並放進待寫入的清單。檢查順序和 Node 相同，只回報第一個錯誤。
func (t *tradeImport) add(idx int, row any) error {
	s := readSecurity(row)
	rawDate, kind := cell(row, "date", "日期"), cell(row, "type", "類型")
	rawShares, rawPrice := cell(row, "shares", "股數"), cell(row, "price", "成交價")
	// 贈股的單價就是 0，要明確寫 0 才接受。賣出不行。
	free := stocks.WrittenZero(rawPrice) && tradeType(kind) == "buy"
	if !jsin.Truthy(rawDate) || !jsin.Truthy(kind) || !jsin.Truthy(rawShares) || !jsin.Truthy(rawPrice) && !free || !s.valid() {
		t.reject(idx, s.incomplete())
		return nil
	}
	v := tradeRow{kind: tradeType(kind), date: date(rawDate), shares: number(rawShares), price: number(rawPrice)}
	if v.date == "" {
		t.reject(idx, "日期不存在，或格式不是 YYYY-MM-DD")
		return nil
	}
	if !stocks.ValidShares(v.shares, s.market) {
		unit := "整數"
		if stocks.AllowsFractionalShares(s.market) {
			unit = "數"
		}
		t.reject(idx, "股數必須為正"+unit+"（"+s.symbol+"）")
		return nil
	}
	if !free && (!finite(v.price) || !(v.price > 0)) {
		t.reject(idx, "成交價必須為有限且正數")
		return nil
	}
	amount := func(keys ...string) (float64, bool) {
		raw := cell(row, keys...)
		if blank(raw) {
			return 0, false
		}
		return number(raw), true
	}
	var charged, taxed bool
	v.fee, charged = amount("fee", "手續費")
	v.tax, taxed = amount("tax", "交易稅")
	v.realized, _ = amount("realizedPl", "realized_pl", "已實現損益")
	if !finite(v.fee, v.tax, v.realized) || v.fee < 0 || v.tax < 0 {
		t.reject(idx, "手續費、交易稅與已實現損益必須為有限數值，手續費與交易稅不可為負")
		return nil
	}
	if v.kind == "" {
		t.reject(idx, "未知類型「"+jsin.Text(kind)+"」，請填「買進」或「賣出」")
		return nil
	}
	note := cell(row, "note", "備註")
	v.note = text(note)
	// 檔案裡沒有關聯欄位可以判斷，只能認系統寫的「[DRIP] 股利再投資」。
	// 單價 0 的不必擋：配股由股利匯出負責，會出現在交易檔的都對不到股利紀錄。
	if _, isText := note.(string); isText && v.kind == "buy" && stocks.IsDripTransaction(v.note) {
		t.reject(idx, "股利合成買進請透過股利 CSV 匯入，以保留與股利紀錄的連結")
		return nil
	}

	stock := t.stocks[s]
	stockType := s.kind(row)
	if stock != nil && stock.StockType != "" {
		stockType = stock.StockType
	}
	dayTrade := parseBool(cell(row, "dayTrade", "day_trade", "現股當沖"), false)
	if dayTrade && (v.kind != "sell" || !stocks.CanMarkDayTrade(stockType, s.market, v.date)) {
		t.reject(idx, "現股當沖僅適用於台股一般股票賣出交易")
		return nil
	}
	if name := cell(row, "accountName", "帳戶"); jsin.Truthy(name) {
		v.accountID = accountNamed(t.accounts, jsin.Text(name), dayTrade) // 找不到時照樣匯入，只是沒有帳戶
	}
	trade := importedTrade{sourceID(row, tradeIDKeys), stocks.TransactionHash(v.date, s.symbol, v.kind, v.shares, v.price, v.accountID, s.market)}
	if t.seen.duplicate(trade) {
		t.skipped++ // 重複的資料不算錯誤
		return nil
	}
	if v.kind == "sell" {
		reason, err := t.checkDayTrade(idx, v, stock, dayTrade)
		if err != nil {
			return err
		}
		if reason != "" {
			t.reject(idx, reason)
			return nil
		}
	}

	if !charged { // 留白和手動新增一樣自動計算，明確填 0 才是 0
		var err error
		if v.fee, err = stocks.CalcFeeForTrade(v.shares, v.price, t.settings, s.market); err != nil {
			return err
		}
	}
	autoTax := parseBool(cell(row, "taxAutoCalculated", "tax_auto_calculated", "稅額自動計算"), true)
	if v.kind == "sell" && !taxed && autoTax {
		var err error
		if v.tax, err = stocks.CalcTaxForTrade(v.shares, v.price, stockType, t.settings, s.market, dayTrade, v.date, s.symbol); err != nil {
			return err
		}
	}
	v.autoTax, v.dayTrade = bit(autoTax), bit(dayTrade)
	v.stockID = t.ensureStock(s, row, stock, stockType, v.price)
	if dayTrade {
		t.marked[dbq.StockFilesDayTradeDaysRow{StockID: v.stockID, Date: v.date, AccountID: v.accountID}] = true
	}
	if at, keep := createdAt(row, tradeTimeKeys...); at != nil {
		v.createdAt = strconv.FormatInt(*at, 10)
	} else if !keep {
		v.createdAt = strconv.FormatInt(t.clock.Next(), 10)
	}
	if v.id = t.seen.accept(trade); v.id == "" {
		v.id = ids.New()
	}
	t.pending = append(t.pending, v)
	t.imported++
	return nil
}

// checkDayTrade 檢查賣出和當天的現股當沖，不通過時回傳原因。
//
// 檢查要讀資料庫，所以先把前面的列寫進去。當天沒有任何當沖賣出時一定通過，不必查詢，
// 一般的匯入檔才能整批寫入。
func (t *tradeImport) checkDayTrade(idx int, v tradeRow, stock *dbq.StockFilesStocksRow, dayTrade bool) (string, error) {
	const uncovered = "現股當沖需有同帳戶、同日、同標的且股數足夠的現款買進交易"
	switch {
	case dayTrade && v.accountID == "":
		return "現股當沖需指定證券帳戶", nil
	case dayTrade && stock == nil:
		return uncovered, nil
	case stock == nil, !dayTrade && !t.marked[dbq.StockFilesDayTradeDaysRow{StockID: stock.ID, Date: v.date, AccountID: v.accountID}]:
		return "", nil
	}
	if err := t.flush(); err != nil {
		return "", err
	}
	if dayTrade {
		ok, err := stocks.HasQualifyingDayTradePurchase(t.ctx, t.tx, t.ownerID, stock.ID, v.date, v.shares, v.accountID, "")
		if err != nil || !ok {
			return uncovered, err
		}
	}
	ok, err := stocks.HasValidDayTradeCoverage(t.ctx, t.tx, t.ownerID, []stocks.TradeChange{{
		ID: "csv-row-" + strconv.Itoa(idx), StockID: stock.ID, Date: v.date, Type: v.kind, Shares: v.shares, Price: v.price,
		AccountID: v.accountID, DayTrade: dayTrade,
	}}, nil)
	if err != nil || !ok {
		return "此賣出會使同日現股當沖賣出超出現款買進股數", err
	}
	return "", nil
}

// ensureStock 回傳股票的識別碼，沒有這檔股票時新增。這一列通過所有檢查之後才能呼叫。
func (t *tradeImport) ensureStock(s security, row any, stock *dbq.StockFilesStocksRow, stockType string, price float64) string {
	if stock == nil {
		stock = &dbq.StockFilesStocksRow{ID: ids.New(), Symbol: s.symbol, Market: s.market, Name: newName(row), StockType: stockType}
		t.stocks[s] = stock
		t.newStocks = append(t.newStocks, newStock{stock, price})
	} else if name, ok := betterName(row, stock.Name, s.symbol); ok {
		stock.Name = name
		t.renamed = append(t.renamed, stock)
	}
	return stock.ID
}

func (t *tradeImport) flush() error {
	if len(t.newStocks) > 0 {
		p := dbq.StockFilesInsertStocksParams{UserID: t.ownerID, UpdatedAt: t.d.NowMS()}
		for _, s := range t.newStocks {
			p.Ids, p.Symbols, p.Markets = append(p.Ids, s.ID), append(p.Symbols, s.Symbol), append(p.Markets, s.Market)
			p.Names, p.StockTypes = append(p.Names, s.Name), append(p.StockTypes, s.StockType)
			p.Currencies, p.Prices = append(p.Currencies, stocks.Currency(s.Market)), append(p.Prices, numeric(s.price))
		}
		if err := t.q.StockFilesInsertStocks(t.ctx, p); err != nil {
			return err
		}
		t.newStocks = nil
	}
	if len(t.renamed) > 0 {
		p := dbq.StockFilesRenameStocksParams{UserID: t.ownerID}
		for _, s := range t.renamed {
			p.Ids, p.Names = append(p.Ids, s.ID), append(p.Names, s.Name)
		}
		if err := t.q.StockFilesRenameStocks(t.ctx, p); err != nil {
			return err
		}
		t.renamed = nil
	}
	if len(t.pending) == 0 {
		return nil
	}
	rows := t.pending
	err := t.q.StockFilesInsertTrades(t.ctx, dbq.StockFilesInsertTradesParams{
		UserID:      t.ownerID,
		Ids:         column(rows, func(v tradeRow) string { return v.id }),
		StockIds:    column(rows, func(v tradeRow) string { return v.stockID }),
		Types:       column(rows, func(v tradeRow) string { return v.kind }),
		Dates:       column(rows, func(v tradeRow) string { return v.date }),
		Shares:      column(rows, func(v tradeRow) string { return numeric(v.shares) }),
		Prices:      column(rows, func(v tradeRow) string { return numeric(v.price) }),
		Fees:        column(rows, func(v tradeRow) string { return numeric(v.fee) }),
		Taxes:       column(rows, func(v tradeRow) string { return numeric(v.tax) }),
		AccountIds:  column(rows, func(v tradeRow) string { return v.accountID }),
		Notes:       column(rows, func(v tradeRow) string { return v.note }),
		CreatedAts:  column(rows, func(v tradeRow) string { return v.createdAt }),
		RealizedPls: column(rows, func(v tradeRow) string { return numeric(v.realized) }),
		AutoTaxes:   column(rows, func(v tradeRow) int64 { return v.autoTax }),
		DayTrades:   column(rows, func(v tradeRow) int64 { return v.dayTrade }),
	})
	t.pending = t.pending[:0]
	return err
}

func column[T, U any](rows []T, field func(T) U) []U {
	out := make([]U, len(rows))
	for i, row := range rows {
		out[i] = field(row)
	}
	return out
}

func bit(b bool) int64 {
	if b {
		return 1
	}
	return 0
}
