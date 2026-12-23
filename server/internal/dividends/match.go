package dividends

import (
	"slices"
	"strings"
	"time"

	"github.com/es94111/AssetPilot/server/internal/stocks"
)

// record 是一筆已經有的股利。
type record struct {
	date, note   string
	cash, shares float64
}

// matcher 對應 createRecordMatcher，判斷一檔股票的除權息是不是已經有紀錄。
//
// 紀錄的日期等於除權息日就算已經有，不管金額與種類，所以以前寫錯的紀錄不會再補一筆。
// 另外兩種情況的紀錄日期不等於任何一次除權息，每筆只能抵一次：
//   - 同月的自動同步紀錄：使用者改過日期。
//   - 同月已有自動同步紀錄時，除權息當月到除權息日後 90 天內的手動紀錄：
//     以前同月第二次會被略過，使用者可能已經依發放日自己補上。
type matcher struct {
	recorded []record
	used     []bool
	dates    map[string]bool // 這檔股票所有的除權息日
}

const manualWindow = 90 * 24 * time.Hour // 除權息到發放通常在兩個月內

func (m *matcher) has(e event) bool {
	if slices.ContainsFunc(m.recorded, func(r record) bool { return r.date == e.date }) {
		return true
	}
	month, source := e.date[:7], e.source()+"自動同步"
	synced := func(r record) bool { return strings.HasPrefix(r.date, month) && strings.Contains(r.note, source) }
	use := func(ok func(record) bool) bool {
		for i, r := range m.recorded {
			if !m.used[i] && !m.dates[r.date] && e.couldBe(r) && ok(r) {
				m.used[i] = true
				return true
			}
		}
		return false
	}
	if use(synced) {
		return true
	}
	if !slices.ContainsFunc(m.recorded, synced) {
		return false
	}
	until := ""
	if at, err := time.Parse(time.DateOnly, e.date); err == nil {
		until = at.Add(manualWindow).Format(time.DateOnly)
	}
	return use(func(r record) bool {
		return !strings.Contains(r.note, source) && r.date >= month+"-01" && r.date <= until
	})
}

func (m *matcher) add(r record) {
	m.recorded, m.used = append(m.recorded, r), append(m.used, false)
}

// couldBe 排除種類明顯不同的紀錄：只有配股的不是除息，只有現金的不是除權。
func (e event) couldBe(r record) bool {
	switch e.kind {
	case "息":
		return r.cash > 0 || r.shares == 0
	case "權":
		return r.shares > 0 || r.cash == 0
	}
	return true
}

func (e event) source() string {
	if e.market == stocks.US {
		return "Yahoo Finance"
	}
	return "TWSE"
}
