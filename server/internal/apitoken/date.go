package apitoken

import (
	"fmt"
	"math"
	"regexp"
	"strconv"
	"time"

	"github.com/es94111/AssetPilot/server/internal/usertime"
)

var dateText = regexp.MustCompile(`^(\d{4}|[+-]\d{6})(?:-(\d\d)(?:-(\d\d))?)?(?:[T ](\d\d):(\d\d)(?::(\d\d)(?:\.(\d+))?)?(Z|[+-]\d\d:?\d\d)?)?$`)

// maxDate 是 JavaScript 的 Date 能表示的最大毫秒數。
const maxDate = 8.64e15

// parseDate 對應 new Date(v).getTime()，無效時 ok 是 false。
//
// 文字只接受 ISO 8601。Node 另外會猜測 "Apr 29 2027"、"2027/1/2" 這類寫法，這裡視為無效。
// 只有日期時是 UTC，有時間但沒有時區時是伺服器當地時間，都與 JavaScript 相同。
func parseDate(v any) (ms int64, ok bool) {
	switch x := v.(type) {
	case nil:
		return 0, true
	case bool:
		if x {
			return 1, true
		}
		return 0, true
	case float64:
		if math.IsNaN(x) || math.Abs(x) > maxDate {
			return 0, false
		}
		return int64(x), true
	}
	m := dateText.FindStringSubmatch(jsString(v))
	if m == nil || m[1] == "-000000" {
		return 0, false
	}
	part := func(i, missing int) int {
		if m[i] == "" {
			return missing
		}
		n, _ := strconv.Atoi(m[i]) // 樣式已經保證是數字
		return n
	}
	month, day, hour, minute, second := part(2, 1), part(3, 1), part(4, 0), part(5, 0), part(6, 0)
	milli, _ := strconv.Atoi((m[7] + "000")[:3])
	if month < 1 || month > 12 || day < 1 || day > 31 || minute > 59 || second > 59 ||
		hour > 24 || hour == 24 && minute+second+milli > 0 {
		return 0, false
	}
	loc := time.UTC
	if zone := m[8]; zone == "" && m[4] != "" {
		loc = time.Local
	} else if len(zone) > 1 {
		h, _ := strconv.Atoi(zone[1:3])
		min, _ := strconv.Atoi(zone[len(zone)-2:])
		if h > 23 || min > 59 {
			return 0, false
		}
		offset := (h*60 + min) * 60
		if zone[0] == '-' {
			offset = -offset
		}
		loc = time.FixedZone("", offset)
	}
	// 2 月 30 日會順延到 3 月，JavaScript 也是。
	at := time.Date(part(1, 0), time.Month(month), day, hour, minute, second, milli*int(time.Millisecond), loc).UnixMilli()
	return at, math.Abs(float64(at)) <= maxDate
}

// isoTime 對應 toIsoUtc。西元 9999 年以後，JavaScript 會寫成 +010000 這種六位數年份。
func isoTime(ms int64) string {
	if at := time.UnixMilli(ms).UTC(); at.Year() > 9999 {
		return fmt.Sprintf("+%06d", at.Year()) + at.Format("-01-02T15:04:05.000Z")
	}
	return usertime.ISOMillis(ms)
}
