package accounts

import (
	"cmp"
	"context"
	"net/http"
	"regexp"
	"slices"
	"strconv"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/rates"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

const (
	defaultMonths = 12
	maxMonths     = 60
)

// MonthCount 讀取走勢的 months，看不懂時是 12，超出範圍時取最接近的。
func MonthCount(raw string) int {
	n, err := strconv.Atoi(raw)
	if err != nil {
		return defaultMonths
	}
	return max(1, min(n, maxMonths))
}

// MonthEnds 列出 today 以前最近 count 個月底，由早到晚，不含本月。
func MonthEnds(today string, count int) ([]string, error) {
	now, err := time.Parse(time.DateOnly, today)
	if err != nil {
		return nil, err
	}
	out := make([]string, count)
	for i := range out {
		out[i] = time.Date(now.Year(), now.Month()-time.Month(count-i-1), 0, 0, 0, 0, 0, time.UTC).Format(time.DateOnly)
	}
	return out, nil
}

// balancePoint 是帳戶在某一天結束時的餘額。
type balancePoint struct {
	Date       string   `json:"date"`
	Balance    float64  `json:"balance"`    // 帳戶的幣別
	BalanceTWD *float64 `json:"balanceTwd"` // 用現在的匯率，沒有匯率時是 null
}

type balanceHistory struct {
	Currency string         `json:"currency"`
	Points   []balancePoint `json:"points"`
}

func (h handlers) history(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	today, err := usertime.Today(h.d.Now(), id.Timezone)
	if err != nil {
		return nil, err
	}
	ends, err := MonthEnds(today, MonthCount(r.URL.Query().Get("months"))-1)
	if err != nil {
		return nil, err
	}
	var out balanceHistory
	if err := h.d.Store.ReadSnapshot(r.Context(), func(tx pgx.Tx) error {
		a, err := owned(r.Context(), dbq.New(tx), id.OwnerID, r.PathValue("id"), notFound)
		if err == nil {
			out, err = loadHistory(r.Context(), tx, a, ends, today, id.Timezone)
		}
		return err
	}); err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, out)
}

// loadHistory 計算每個月底與今天的餘額，算法和帳戶頁相同。月底只算到那一天，
// 最後一點就是帳戶頁的餘額，和總資產走勢一樣包含日期在今天以後的交易。
func loadHistory(ctx context.Context, tx pgx.Tx, a dbq.Account, ends []string, today, timezone string) (balanceHistory, error) {
	table, err := rates.Load(ctx, tx, a.UserID)
	if err != nil {
		return balanceHistory{}, err
	}
	currency := money.NormalizeCurrency(deref(a.Currency))
	_, known := table.Lookup(currency)
	rate := table[currency]
	if rate <= 0 { // 沒有匯率時是 1，和帳戶頁相同
		if rate, err = rates.ToTWD(ctx, tx, a.UserID, currency); err != nil {
			return balanceHistory{}, err
		}
	}
	// 和帳戶頁一樣讀整本帳本再挑出這個帳戶。餘額是浮點數相加，讀出的先後不同時，剛好半分的餘額會差 1 分。
	rows, err := dbq.New(tx).HomeEntries(ctx, a.UserID)
	if err != nil {
		return balanceHistory{}, err
	}
	type change struct {
		date   string
		amount float64
	}
	var changes []change
	for _, e := range rows {
		if e.AccountID == a.ID {
			changes = append(changes, change{e.Date, Delta(Entry{e.Type, e.Amount, e.Currency, e.OriginalAmount}, currency, rate)})
		}
	}
	out := balanceHistory{Currency: currency}
	add := func(date string, balance float64) {
		p := balancePoint{Date: date, Balance: money.Round2(balance)}
		if known {
			p.BalanceTWD = new(money.Round2(p.Balance * rate))
		}
		out.Points = append(out.Points, p)
	}
	final := deref(a.InitialBalance)
	for _, c := range changes {
		final += c.amount
	}
	slices.SortStableFunc(changes, func(x, y change) int { return cmp.Compare(x.date, y.date) })
	start := createdOn(a.CreatedAt, timezone)
	if len(changes) > 0 && (start == "" || changes[0].date < start) {
		start = changes[0].date // 匯入的舊交易可以比帳戶建立的日子早
	}
	balance, next := deref(a.InitialBalance), 0
	for _, date := range ends {
		for ; next < len(changes) && changes[next].date <= date; next++ {
			balance += changes[next].amount
		}
		if start != "" && start <= date {
			add(date, balance)
		}
	}
	add(today, final)
	return out, nil
}

var milliseconds = regexp.MustCompile(`^\d{12,13}$`)

// createdOn 是帳戶建立的日期。現在存成 YYYY-MM-DD，舊資料可能是毫秒或 ISO 時刻，看不懂時是空字串。
func createdOn(created *string, timezone string) string {
	text := deref(created)
	if usertime.ValidDate(text) {
		return text
	}
	at, err := time.Parse(time.RFC3339, text)
	if milliseconds.MatchString(text) {
		var ms int64
		ms, err = strconv.ParseInt(text, 10, 64)
		at = time.UnixMilli(ms)
	}
	if err == nil {
		var day string
		if day, err = usertime.Today(at, timezone); err == nil {
			return day
		}
	}
	if len(text) >= 10 && usertime.ValidDate(text[:10]) { // YYYY-MM-DD HH:mm:ss
		return text[:10]
	}
	return ""
}
