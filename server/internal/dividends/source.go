package dividends

import (
	"context"
	"errors"
	"net/url"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"time"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/upstream"
)

const (
	cacheTTL      = 30 * time.Minute
	sourceTimeout = 30 * time.Second // Node 沒有另外設定，這裡用對外連線的共同上限

	// Node 的快取沒有筆數上限。一份清單是全市場一年約 1,500 筆，每年一份。
	maxLists   = 100
	maxDetails = 5000
)

// Service 保存證交所除權息的快取。整個程式共用一份，用 From 取得。
type Service struct {
	d       *core.Deps
	lists   *upstream.Cache[[]event]
	details *upstream.Cache[*detail]
	wait    func(context.Context, time.Duration) error // 測試換成不等待
}

// From 取得共用的除權息服務。
func From(d *core.Deps) *Service {
	return core.Shared(d, func(d *core.Deps) *Service {
		return &Service{
			d: d, wait: wait,
			lists:   upstream.NewCache[[]event](cacheTTL, maxLists, d.Now),
			details: upstream.NewCache[*detail](cacheTTL, maxDetails, d.Now),
		}
	})
}

func wait(ctx context.Context, d time.Duration) error {
	timer := time.NewTimer(d)
	defer timer.Stop()
	select {
	case <-timer.C:
		return nil
	case <-ctx.Done():
		return ctx.Err()
	}
}

// event 是一筆除權息。
type event struct {
	market, symbol string
	date           string  // YYYY-MM-DD，看不懂時是空字串
	perShare       float64 // 每股金額。證交所的「權息」是兩者的價值合計
	kind           string  // 息、權、權息
	key            string  // 來源自己的識別，用來去除重複
}

// detail 是一次除權的明細。
type detail struct{ cashPerShare, sharesPer1000 float64 }

var (
	errShape = errors.New("回應的欄位型別不正確")
	noList   = regexp.MustCompile("沒有符合|小於|大於")
)

// list 對應 fetchTwseDividendList：全市場在這段期間的除權息，日期是 YYYYMMDD。
// 這段期間沒有除權息是空清單，查詢失敗是錯誤，都不留快取。內容共用快取，不要修改。
func (s *Service) list(ctx context.Context, from, to string) ([]event, error) {
	return s.lists.Load(ctx, from+"_"+to, func(ctx context.Context) ([]event, time.Time, error) {
		until := s.d.Now().Add(cacheTTL)
		payload, err := upstream.GetJSON(ctx, s.d.HTTP, sourceTimeout,
			"https://www.twse.com.tw/rwd/zh/exRight/TWT49U?response=json&startDate="+from+"&endDate="+to, nil)
		if err != nil {
			return nil, time.Time{}, err
		}
		body, _ := payload.(map[string]any)
		// 證交所只用文字說明沒有資料或日期超出範圍，其他文字都當成查詢失敗。
		if stat := jsin.Text(body["stat"]); noList.MatchString(stat) {
			return nil, time.Time{}, nil
		} else if stat != "OK" {
			return nil, time.Time{}, errors.New("證交所回應 " + stat)
		}
		events, err := parseList(body["data"])
		return events, until, err
	})
}

// detail 對應 fetchTwseDividendDetail，查不到或連線失敗時是 nil。
func (s *Service) detail(ctx context.Context, symbol, ymd string) *detail {
	found, err := s.details.Load(ctx, symbol+"_"+ymd, func(ctx context.Context) (*detail, time.Time, error) {
		until := s.d.Now().Add(cacheTTL)
		payload, err := upstream.GetJSON(ctx, s.d.HTTP, sourceTimeout,
			"https://www.twse.com.tw/rwd/zh/exRight/TWT49UDetail?response=json&STK_NO="+url.QueryEscape(symbol)+"&T1="+ymd, nil)
		if err != nil {
			return nil, time.Time{}, err
		}
		body, _ := payload.(map[string]any)
		rows, _ := body["data"].([]any)
		if body["stat"] != "ok" || len(rows) == 0 { // 這支是小寫，清單是大寫
			return nil, time.Time{}, nil
		}
		row, ok := rows[0].([]any)
		if !ok {
			return nil, time.Time{}, errShape
		}
		amount := func(i int) float64 { return parseFloat(digits.FindString(cell(row, i))) }
		return &detail{cashPerShare: amount(2), sharesPer1000: amount(4)}, until, nil
	})
	if err != nil {
		s.warn("證交所除權明細查詢失敗", err)
	}
	return found
}

func (s *Service) warn(message string, err error) {
	s.d.Log.Warn(message, "err", err, "cause", errors.Unwrap(err))
}

func parseList(data any) ([]event, error) {
	rows, ok := data.([]any)
	if !ok {
		return nil, errShape
	}
	events := make([]event, len(rows))
	for i, r := range rows {
		row, _ := r.([]any)
		if len(row) == 0 {
			return nil, errShape
		}
		date, ok := row[0].(string)
		if !ok {
			return nil, errShape
		}
		e := event{market: "TW", symbol: cell(row, 1), date: rocDate(date), kind: cell(row, 6)}
		e.perShare = parseFloat(strings.ReplaceAll(cell(row, 5), ",", ""))
		if len(row) > 11 && jsin.Truthy(row[11]) {
			e.key = jsin.Text(row[11])
		}
		events[i] = e
	}
	if len(events) > 0 && !slices.ContainsFunc(events, func(e event) bool { return e.date != "" }) {
		return nil, errShape
	}
	return events, nil
}

// cell 對應 String(row[i])，沒有這一欄時是空字串。
func cell(row []any, i int) string {
	if i >= len(row) {
		return ""
	}
	return jsin.Text(row[i])
}

var (
	rocPattern  = regexp.MustCompile(`(\d+)年(\d+)月(\d+)日`)
	digits      = regexp.MustCompile(`[\d.]+`)
	floatPrefix = regexp.MustCompile(`^[+-]?(\d+\.?\d*|\.\d+)([eE][+-]?\d+)?`)
)

// rocDate 對應 convertRocDate，把「115年07月15日」寫成 2026-07-15。
func rocDate(s string) string {
	m := rocPattern.FindStringSubmatch(s)
	if m == nil {
		return ""
	}
	year, _ := strconv.Atoi(m[1])
	pad := func(s string) string { return strings.Repeat("0", max(0, 2-len(s))) + s }
	return strconv.Itoa(year+1911) + "-" + pad(m[2]) + "-" + pad(m[3])
}

// parseFloat 對應 parseFloat(s) || 0。
func parseFloat(s string) float64 {
	n, err := strconv.ParseFloat(floatPrefix.FindString(jsin.Trim(s)), 64)
	if err != nil {
		return 0
	}
	return n
}
