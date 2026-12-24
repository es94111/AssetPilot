// Package reports 提供報表：收支彙總、分類彙整、基準幣別換算、熱力圖與滿月資訊版，以及 GET /api/reports。
//
// 儀表板在 internal/dashboard，收支彙總的部分使用這裡的 LoadIncomeExpense 與 LoadPeriod。
package reports

import (
	"errors"
	"fmt"
	"math"
	"slices"
	"strconv"
	"time"

	"github.com/cockroachdb/apd/v3"

	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/money"
)

type HeatmapCell struct {
	Date    string  `json:"date"`
	Weekday int     `json:"weekday"`
	Amount  float64 `json:"amount"`
	Level   int     `json:"level"`
	InRange bool    `json:"inRange"`
}

type MonthLabel struct {
	WeekIndex int `json:"weekIndex"`
	Year      int `json:"year"`
	Month     int `json:"month"`
}

type LevelRange struct {
	Level int     `json:"level"`
	Min   float64 `json:"min"`
	Max   float64 `json:"max"`
}

type Heatmap struct {
	From        string           `json:"from"`
	To          string           `json:"to"`
	Weeks       [][7]HeatmapCell `json:"weeks"`
	MonthLabels []MonthLabel     `json:"monthLabels"`
	LevelRanges []LevelRange     `json:"levelRanges"`
	Total       float64          `json:"total"`
	ActiveDays  int              `json:"activeDays"`
	MaxAmount   float64          `json:"maxAmount"`
	MaxDate     *string          `json:"maxDate"`
}

// 只接受日期範圍內的有限非負數字或數字字串。空字串和布林值不能當成零元紀錄。
func heatmapAmounts(daily map[string]any, from, to string) map[string]float64 {
	amounts := make(map[string]float64)
	for date, raw := range daily {
		if date < from || date > to {
			continue
		}
		if _, err := time.Parse(time.DateOnly, date); err != nil {
			continue
		}
		switch v := raw.(type) {
		case string:
			if jsin.Trim(v) == "" {
				continue
			}
		case float64:
		default:
			continue
		}
		if n := jsin.Number(raw); n >= 0 && !math.IsInf(n, 1) {
			// JSON.stringify(-0) 和 JSON.stringify(0) 都輸出 0。
			amounts[date] = math.Abs(n)
		}
	}
	return amounts
}

// 同額日取排名區間 [i,j) 的中點，最高額一律使用第四級。零元獨立標示，不參與排名。
func heatmapLevels(amounts map[string]float64) map[float64]int {
	positive := make([]float64, 0, len(amounts))
	for _, v := range amounts {
		if v > 0 {
			positive = append(positive, v)
		}
	}
	slices.Sort(positive)
	levels := map[float64]int{0: 1}
	n := len(positive)
	for i := 0; i < n; {
		j := i + 1
		for j < n && positive[j] == positive[i] {
			j++
		}
		level := (2*(i+j) + n - 1) / n // ceil(4 * (i+j) / (2*n))
		if j == n {
			level = 4
		}
		levels[positive[i]] = level
		i = j
	}
	return levels
}

func (h *Heatmap) labelWeek(first time.Time) {
	label := MonthLabel{WeekIndex: len(h.Weeks), Year: first.Year(), Month: int(first.Month())}
	if n := len(h.MonthLabels); n > 0 {
		prev := h.MonthLabels[n-1]
		if label.Year == prev.Year && label.Month == prev.Month {
			return
		}
		// 第一週若只剩月底幾天，將標籤位置讓給下個月。
		if label.WeekIndex-prev.WeekIndex < 3 {
			h.MonthLabels = h.MonthLabels[:n-1]
		}
	}
	h.MonthLabels = append(h.MonthLabels, label)
}

// BuildHeatmap 對應 lib/reportHeatmap.ts。日期以 UTC 運算，每週從星期日開始。
func BuildHeatmap(daily map[string]any, from, to string) (Heatmap, error) {
	start, err := time.Parse(time.DateOnly, from)
	if err != nil {
		return Heatmap{}, err
	}
	end, err := time.Parse(time.DateOnly, to)
	if err != nil {
		return Heatmap{}, err
	}
	if start.After(end) {
		return Heatmap{}, errors.New("from must not be after to")
	}
	amounts := heatmapAmounts(daily, from, to)
	levels := heatmapLevels(amounts)
	h := Heatmap{From: from, To: to, ActiveDays: len(amounts)}
	var ranges [5]LevelRange
	var total apd.Decimal
	sunday := start.AddDate(0, 0, -int(start.Weekday()))
	for ; !sunday.After(end); sunday = sunday.AddDate(0, 0, 7) {
		if sunday.Before(start) {
			h.labelWeek(start)
		} else {
			h.labelWeek(sunday)
		}
		var week [7]HeatmapCell
		for i := range week {
			day := sunday.AddDate(0, 0, i)
			date := day.Format(time.DateOnly)
			if day.Year() < 0 || day.Year() > 9999 {
				// 只有區間外的補格可能跨出四位數年份。沿用 toISOString().slice(0, 10)。
				date = fmt.Sprintf("%+07d-%02d", day.Year(), day.Month())
			}
			cell := HeatmapCell{Date: date, Weekday: i, InRange: !day.Before(start) && !day.After(end)}
			if v, ok := amounts[date]; ok {
				cell.Amount, cell.Level = v, levels[v]
				r := &ranges[cell.Level]
				if r.Level == 0 {
					*r = LevelRange{Level: cell.Level, Min: v, Max: v}
				} else {
					r.Min, r.Max = min(r.Min, v), max(r.Max, v)
				}
				if h.MaxDate == nil || v > h.MaxAmount {
					h.MaxDate, h.MaxAmount = &date, v
				}
				// Node 用 Number 排名，再按日期用 Decimal(String(amount)) 累計。
				value, _, err := apd.NewFromString(strconv.FormatFloat(v, 'g', -1, 64))
				if err != nil {
					return Heatmap{}, err
				}
				if _, err := money.Default.Add(&total, &total, value); err != nil {
					return Heatmap{}, err
				}
			}
			week[i] = cell
		}
		h.Weeks = append(h.Weeks, week)
	}
	for _, r := range ranges {
		if r.Level > 0 {
			h.LevelRanges = append(h.LevelRanges, r)
		}
	}
	h.Total, err = total.Float64()
	return h, err
}
