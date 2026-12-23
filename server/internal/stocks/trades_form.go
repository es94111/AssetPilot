package stocks

import (
	"context"
	"encoding/json"
	"errors"
	"math"
	"net/http"
	"regexp"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

const maxTradeBody = 10 << 20 // 和入口的上限相同

func badRequest(message string) error { return httpapi.Reject(http.StatusBadRequest, message) }

// tradeForm 是新增與修改共用的欄位。
type tradeForm struct {
	body          jsin.Body
	date, kind    string
	shares, price float64
	fee, tax      *float64 // 使用者自己填的金額，nil 代表要自動計算
	note          string
	zeroPrice     bool // 正在修改的買進原本單價就是 0（贈股），可以維持 0
}

func readTrade(r *http.Request) *tradeForm {
	body := jsin.Read(r.Body, maxTradeBody)
	kind, _ := body["type"].(string)
	return &tradeForm{body: body, date: usertime.NormalizeDate(jsin.String(body["date"])), kind: kind, note: jsin.String(body["note"])}
}

var writtenZero = regexp.MustCompile(`^(0+(\.0*)?|\.0+)$`)

// WrittenZero 對應 isWrittenZero：單價是不是明確寫了 0。留白、負數與看不懂的文字都不算。
func WrittenZero(v any) bool {
	switch x := v.(type) {
	case float64:
		return x == 0
	case string:
		return writtenZero.MatchString(jsin.Trim(x))
	}
	return false
}

// readNumbers 依 Node 的順序檢查類型、股數、價格、手續費與稅費，回報第一個錯誤。
func (f *tradeForm) readNumbers() error {
	if f.kind != "buy" && f.kind != "sell" {
		return badRequest("交易類型無效")
	}
	positive := func(name string) (float64, bool) {
		n := jsin.Number(f.body[name])
		return n, n > 0 && !math.IsInf(n, 0)
	}
	var ok bool
	if f.shares, ok = positive("shares"); !ok {
		return badRequest("股數必須為正數")
	}
	if f.price, ok = positive("price"); !ok && !(f.zeroPrice && f.price == 0) {
		return badRequest("價格必須為正數")
	}
	manual := func(name, label string) (*float64, error) {
		v := f.body[name]
		if v == nil || v == "" {
			return nil, nil
		}
		n := jsin.Number(v)
		if math.IsInf(n, 0) || !(n >= 0) {
			return nil, badRequest(label + "不可為負或非數字")
		}
		return &n, nil
	}
	var err error
	if f.fee, err = manual("fee", "手續費"); err != nil {
		return err
	}
	f.tax, err = manual("tax", "稅費")
	return err
}

// charges 決定要存的手續費與稅。沒填的才自動計算，並使用請求的原始文字，避免先轉成浮點數。
func (f *tradeForm) charges(ctx context.Context, tx pgx.Tx, ownerID string, stock dbq.StockTradesStockRow, dayTrade bool) (fee, tax float64, err error) {
	stockType, market := value(stock.StockType), value(stock.Market)
	settings, err := LoadSettings(ctx, tx, ownerID)
	if err != nil {
		return 0, 0, err
	}
	if f.fee != nil {
		fee = *f.fee
	} else if fee, err = CalcFeeForTrade(f.body["shares"], f.body["price"], settings, market); err != nil {
		return 0, 0, err
	}
	if f.tax != nil {
		tax = *f.tax
	} else if f.kind == "sell" {
		tax, err = CalcTaxForTrade(f.body["shares"], f.body["price"], stockType, settings, market, dayTrade, f.date, stock.Symbol)
	}
	return fee, tax, err
}

// securitiesAccount 確認帳戶屬於擁有者，並回答能不能用於當沖。
// 刪除帳戶和改掉證券類型都會先拿 stocks 鎖，所以要在上鎖之後才呼叫。
func securitiesAccount(ctx context.Context, tx pgx.Tx, ownerID, accountID string) (bool, error) {
	a, err := dbq.New(tx).StockTradesAccount(ctx, dbq.StockTradesAccountParams{ID: accountID, UserID: ownerID})
	if errors.Is(err, pgx.ErrNoRows) {
		return false, badRequest("帳戶不存在或無權限")
	}
	return value(a.Category) == "securities" || value(a.AccountType) == "證券帳戶", err
}

func (f *tradeForm) checkDayTradeKind(stockType, market string) error {
	if !CanMarkDayTrade(stockType, market, f.date) {
		return badRequest("現股當沖僅適用台股一般股票（ETF／權證不適用）")
	}
	if f.kind != "sell" {
		return badRequest("現股當沖標記僅適用於賣出交易")
	}
	return nil
}

func (f *tradeForm) checkDayTradeAccount(ctx context.Context, tx pgx.Tx, ownerID, stockID, accountID, excludeID string, securities bool) error {
	if !securities {
		return badRequest("現股當沖需指定證券帳戶類型的帳戶")
	}
	covered, err := HasQualifyingDayTradePurchase(ctx, tx, ownerID, stockID, f.date, f.shares, accountID, excludeID)
	if err == nil && !covered {
		err = badRequest("現股當沖需有同帳戶、同日、同標的且股數足夠的現款買進交易")
	}
	return err
}

func bit(b bool) *int64 {
	var n int64
	if b {
		n = 1
	}
	return &n
}

// deletionError 把 DeleteTransactions 的錯誤換成 Node 的回應。單筆與整批的文字不同。
func deletionError(err error, synthetic, coverage string) error {
	var negative *NegativeHoldingError
	switch {
	case errors.Is(err, ErrSyntheticTrade):
		return badRequest(synthetic)
	case errors.Is(err, ErrDayTradeCoverage):
		return badRequest(coverage)
	case errors.As(err, &negative):
		return badRequest(negative.Error())
	}
	return err
}

// texts 對應 jsonb_array_elements_text：文字原樣，null 略過，其他值取 JSON 的寫法。
func texts(list []any) []string {
	out := make([]string, 0, len(list))
	for _, v := range list {
		switch x := v.(type) {
		case nil:
		case string:
			out = append(out, x)
		default:
			b, _ := json.Marshal(x) // 由 JSON 解出來的值一定能再轉回去
			out = append(out, string(b))
		}
	}
	return out
}
