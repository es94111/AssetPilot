package quotes

import (
	"errors"
	"slices"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/textx"
)

var errColumns = errors.New("日成交資訊的欄位名稱對不上")

// columns 是「個股日成交資訊」每一欄的位置。
// change 是漲跌，沒有這一欄時是 -1。
type columns struct{ date, volume, open, high, low, close, change int }

// dayColumns 對應同名的 Node 函式：依回應的 fields 找出欄位，欄位順序改變時才不會把最低價當成收盤價。
// 沒有 fields 時用固定的位置，有 fields 卻對不上時 ok 是 false，要當成查不到。
// 證交所寫「收盤價」，櫃買寫「收盤」與「日 期」。
func dayColumns(fields any) (_ columns, ok bool) {
	if fields == nil {
		return columns{0, 1, 3, 4, 5, 6, 7}, true
	}
	names := list(fields)
	find := func(wanted ...string) int {
		return slices.IndexFunc(names, func(v any) bool {
			name, _ := v.(string)
			return slices.Contains(wanted, strings.Map(func(r rune) rune {
				if textx.IsSpace(r) {
					return -1
				}
				return r
			}, name))
		})
	}
	c := columns{
		date: find("日期"), volume: find("成交股數", "成交張數"), open: find("開盤價", "開盤"),
		high: find("最高價", "最高"), low: find("最低價", "最低"), close: find("收盤價", "收盤"), change: find("漲跌價差", "漲跌"),
	}
	return c, min(c.date, c.volume, c.open, c.high, c.low, c.close) >= 0
}
