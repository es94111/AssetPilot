package stocks

import (
	"math"
	"strings"

	"github.com/cockroachdb/apd/v3"

	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

// DripNotePrefix 對應 DRIP_SYNTH_NOTE_PREFIX，是股利再投資合成買進的備註開頭。
const DripNotePrefix = "[DRIP] 股利再投資"

func trimStart(s string) string { return strings.TrimLeftFunc(s, textx.IsSpace) }

// IsDripTransaction 對應 isDripSyntheticTransaction。
func IsDripTransaction(note string) bool {
	return strings.HasPrefix(trimStart(note), DripNotePrefix)
}

// IsStockDividendTransaction 對應 isStockDividendSyntheticTransaction。
func IsStockDividendTransaction(note string) bool {
	note = trimStart(note)
	return strings.HasPrefix(note, "[SYNTH] 股票股利") || strings.HasPrefix(note, "股票股利配發")
}

// FromDividend 對應 lib/stockHelpers.ts 的 FROM_DIVIDEND_SQL：交易是不是由股利紀錄產生的買進（配股、股利再投資）。
// 是一段 SQL 條件，st 是 stock_transactions 的別名。這種買進只能從股利紀錄修改或刪除，也不和一般交易一起匯出。
// db/queries 的 stock_trades.sql 與 stock_files.sql 有同一段條件，要一起改。
//
// 一定要對得到股利紀錄才算，否則使用者在股利頁也找不到，永遠改不了：
//   - 有關聯：關聯的股利紀錄還在。
//   - 沒有關聯：關聯欄位（#263）推出以前的配股，單價一定是 0。同一檔、同一天要有股數相同的配股，而且那筆股利沒有別的買進。
//
// 不看備註。其他單價 0 的買進是贈股或抽獎，和一般交易一樣可以修改與刪除。
const FromDividend = `(st.type = 'buy' AND EXISTS (
	SELECT 1 FROM stock_dividends sd WHERE sd.user_id = st.user_id AND (sd.id = st.linked_dividend_id
		OR (COALESCE(st.linked_dividend_id, '') = '' AND COALESCE(st.price, 0) = 0
			AND sd.stock_id = st.stock_id AND sd.date = st.date AND sd.stock_dividend_shares > 0 AND ABS(sd.stock_dividend_shares - st.shares) < 0.001
			AND NOT EXISTS (SELECT 1 FROM stock_transactions own WHERE own.user_id = sd.user_id AND own.linked_dividend_id = sd.id AND own.type = 'buy' AND own.price = 0)))))`

// IsStockDividendBuy 是計算持股時用的判斷：股票股利產生的買進。
// 只看備註有沒有這段文字，和 IsStockDividendTransaction 不同。
func IsStockDividendBuy(tradeType string, price float64, note string) bool {
	return tradeType == "buy" && finite(price) == 0 &&
		(strings.Contains(note, "[SYNTH] 股票股利") || strings.Contains(note, "股票股利配發"))
}

// MissingDividendShares 對應同名的 Node 函式：recorded 是每筆股利紀錄的配股，booked 是配股產生的買進。
// 舊資料只有股利紀錄、沒有對應的買進，持股要加上少掉的股數。
// 用浮點數相減的話，賣光後會剩下 0.00000000000003 股。
func MissingDividendShares(recorded, booked []float64) (*apd.Decimal, error) {
	var c calc
	gap := new(apd.Decimal)
	for _, n := range recorded {
		gap = c.add(gap, decimal(n))
	}
	for _, n := range booked {
		gap = c.sub(gap, decimal(n))
	}
	if gap.Negative {
		gap = new(apd.Decimal)
	}
	return gap, c.err
}

// IsProtectedTransaction 對應 isProtectedSyntheticTransaction，依備註判斷。
// 交易的修改與刪除改用 FromDividend。
func IsProtectedTransaction(note string) bool {
	return IsStockDividendTransaction(note) || IsDripTransaction(note)
}

// Flag 對應 normalizeDayTradeFlag：只有明確的真值才算，文字 "false" 不會被當成真。
// 資料庫讀出的 0／1 也可以直接傳入。
func Flag(v any) bool {
	switch x := v.(type) {
	case bool:
		return x
	case float64:
		return x == 1
	case int64:
		return x == 1
	case *int64:
		return x != nil && *x == 1
	case string:
		switch strings.ToLower(textx.Trim(x)) {
		case "1", "true", "yes", "y", "是":
			return true
		}
	}
	return false
}

// DripInput 對應 DripValidationInput。數字欄位沒填請傳 0，Node 的 API 也會先轉成數字。
type DripInput struct {
	Reinvest       any // 請求內容、CSV 或資料庫的原始值，用 Flag 判斷
	CashDividend   float64
	ReinvestShares float64
	ReinvestPrice  float64
	Market         string
}

// Drip 對應 DripValidationResult。沒有再投資時，股數與價格都是 0。
type Drip struct {
	Reinvest       bool
	ReinvestShares float64
	ReinvestPrice  float64
	CashDividend   float64
}

// ValidateDrip 對應 validateDripInput，不成立時回傳 InputError。
func ValidateDrip(in DripInput) (Drip, error) {
	cash := finite(in.CashDividend)
	if !Flag(in.Reinvest) {
		return Drip{CashDividend: cash}, nil
	}
	d := Drip{true, finite(in.ReinvestShares), finite(in.ReinvestPrice), cash}
	switch {
	case !(d.ReinvestShares > 0) || !(d.ReinvestPrice > 0):
		return Drip{}, InputError("股利再投資需填寫正數的再投資股數與每股價格")
	case !ValidShares(d.ReinvestShares, in.Market):
		return Drip{}, InputError("台股再投資股數必須為整數")
	case !(cash > 0):
		return Drip{}, InputError("股利再投資僅適用於含現金股利的紀錄")
	}
	var c calc
	cost := c.mul(decimal(d.ReinvestShares), decimal(d.ReinvestPrice))
	if c.err != nil {
		return Drip{}, c.err
	}
	if cost.Cmp(decimal(cash)) > 0 {
		return Drip{}, InputError("再投資金額不可超過現金股利")
	}
	return d, nil
}

func finite(x float64) float64 {
	if math.IsNaN(x) || math.IsInf(x, 0) {
		return 0
	}
	return x
}

// 舊資料已經用這個格式判斷重複匯入，分隔符號、欄位順序與數字寫法都不能改。
const hashSeparator = "\x01"

// TransactionHash 對應 makeStockTxHash。股數或單價是 0 時和 Node 一樣視為空白。
func TransactionHash(date, symbol, tradeType string, shares, price float64, accountID, market string) string {
	return strings.Join([]string{
		NormalizeMarket(market), date, symbol, tradeType, jsin.String(shares), jsin.String(price), accountID,
	}, hashSeparator)
}

// DividendHash 對應 makeDividendHash。
func DividendHash(date, symbol string, cashDividend, stockDividend float64, market string) string {
	return strings.Join([]string{
		NormalizeMarket(market), date, symbol, jsin.String(cashDividend), jsin.String(stockDividend),
	}, hashSeparator)
}

// jsText 對應 `${數字}`。
func jsText(x float64) string { return string(store.JSNumber(x)) }
