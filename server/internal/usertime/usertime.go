package usertime

import (
	"fmt"
	"regexp"
	"time"

	"github.com/es94111/AssetPilot/server/internal/textx"
)

const (
	monthLayout = "2006-01"
	isoMillis   = "2006-01-02T15:04:05.000Z"
)

// Today 對應 todayInUserTz，回傳 now 在該時區的日期 YYYY-MM-DD。
func Today(now time.Time, tz string) (string, error) { return format(now, tz, time.DateOnly) }

// Month 對應 monthInUserTz，回傳 YYYY-MM。
func Month(at time.Time, tz string) (string, error) { return format(at, tz, monthLayout) }

func format(at time.Time, tz, layout string) (string, error) {
	loc, err := Location(tz)
	if err != nil {
		return "", err
	}
	return at.In(loc).Format(layout), nil
}

// IsFuture 對應 isFutureDateForTz。date 不是有效日期時回傳 false。
func IsFuture(now time.Time, tz, date string) (bool, error) {
	if !ValidDate(date) {
		return false, nil
	}
	today, err := Today(now, tz)
	return err == nil && date > today, err
}

// TimeParts 是某個時刻在使用者時區的各個欄位。Weekday 的星期日為 0。
type TimeParts struct {
	Year    int `json:"year"`
	Month   int `json:"month"`
	Day     int `json:"day"`
	Hour    int `json:"hour"`
	Minute  int `json:"minute"`
	Weekday int `json:"weekday"`
}

// Parts 對應 partsInTz。
func Parts(at time.Time, tz string) (TimeParts, error) {
	loc, err := Location(tz)
	if err != nil {
		return TimeParts{}, err
	}
	at = at.In(loc)
	return TimeParts{at.Year(), int(at.Month()), at.Day(), at.Hour(), at.Minute(), int(at.Weekday())}, nil
}

var taipei = func() *time.Location {
	loc, err := Location(Taipei)
	if err != nil {
		panic(err) // 內嵌的時區資料一定有台北
	}
	return loc
}()

// TodayInTaipei 對應 lib/taipeiTime.ts 的 todayInTaipei。
func TodayInTaipei(now time.Time) string { return now.In(taipei).Format(time.DateOnly) }

// MonthInTaipei 對應 monthInTaipei。
func MonthInTaipei(at time.Time) string { return at.In(taipei).Format(monthLayout) }

// IsFutureInTaipei 對應 lib/taipeiTime.ts 的 isFutureDate。
func IsFutureInTaipei(now time.Time, date string) bool {
	return ValidDate(date) && date > TodayInTaipei(now)
}

// ISO 對應 toIsoUtc(Date) 與 Date.toISOString()，固定三位毫秒並以 Z 結尾。
func ISO(at time.Time) string { return at.UTC().Format(isoMillis) }

// ISOMillis 對應 toIsoUtc(毫秒)。
func ISOMillis(ms int64) string { return ISO(time.UnixMilli(ms)) }

var (
	trailingOffset = regexp.MustCompile(`[+\-]\d{2}:?\d{2}$`)
	// 資料庫舊欄位可能存成 'YYYY-MM-DD HH:mm:ss'，視為 UTC。
	zoneless = regexp.MustCompile(`^(\d{4}-\d{2}-\d{2})[T ](\d{2}:\d{2}:\d{2}(?:\.\d+)?)$`)
)

// ParseISO 對應 toIsoUtc(字串)。帶有時區偏移的輸入一律拒絕。
//
// 只接受 ISO 8601 的日期或以 Z 結尾的時刻。Node 另外會猜測 "Apr 29 2026" 這類寫法、
// 把沒有秒數也沒有 Z 的時刻當成伺服器當地時間，並把 2 月 30 日順延到 3 月，這裡都回傳錯誤。
func ParseISO(value string) (string, error) {
	if value == "" {
		return "", fmt.Errorf("toIsoUtc: 不接受空值")
	}
	if trailingOffset.MatchString(value) {
		return "", fmt.Errorf("toIsoUtc: 不接受帶時區偏移的輸入（%s），必須為 UTC Z", value)
	}
	text := zoneless.ReplaceAllString(value, "${1}T${2}Z")
	for _, layout := range []string{"2006-01-02T15:04:05Z", "2006-01-02T15:04Z", time.DateOnly, monthLayout, "2006"} {
		if at, err := time.Parse(layout, text); err == nil {
			return ISO(at), nil
		}
	}
	return "", fmt.Errorf("toIsoUtc: 無法解析的時間值 %q", value)
}

// ValidDate 對應 isValidIsoDate，日期必須存在。
// 西元 100 年以前視為無效，因為 Date.UTC 會把兩位數年份當成 19xx 年。
func ValidDate(s string) bool {
	_, ok := parseDate(s)
	return ok && s >= "0100"
}

var (
	compactDate = regexp.MustCompile(`^\d{8}$`)
	slashDate   = regexp.MustCompile(`^(\d{4})/(\d{1,2})/(\d{1,2})$`)
)

// NormalizeDate 對應 lib/accountHelpers.ts 的 normalizeDate。接受 2026-01-02、20260102 與 2026/1/2，
// 一律轉成 YYYY-MM-DD，日期不存在時回傳空字串。
func NormalizeDate(s string) string {
	s = textx.Trim(s)
	if compactDate.MatchString(s) {
		s = s[:4] + "-" + s[4:6] + "-" + s[6:]
	} else if m := slashDate.FindStringSubmatch(s); m != nil {
		s = fmt.Sprintf("%s-%02s-%02s", m[1], m[2], m[3])
	}
	if !ValidDate(s) {
		return ""
	}
	return s
}

// time.Parse 單獨使用時也接受一位數的時、逗號小數點與超出範圍的時區。
var grantTime = regexp.MustCompile(`^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?(Z|[+-]([01]\d|2[0-3]):[0-5]\d)$`)

// GrantDeadline 解析編輯授權時明確指定的時間。null 表示清除期限。
// 不沿用建立舊憑證時的寬鬆日期轉換，避免不存在的日期被順延。
func GrantDeadline(raw any, now int64) (int64, bool) {
	if raw == nil {
		return 0, true
	}
	text, ok := raw.(string)
	if !ok || !grantTime.MatchString(text) {
		return 0, false
	}
	at, err := time.Parse(time.RFC3339Nano, text)
	if err != nil || at.UnixMilli() <= now || at.UTC().Year() > 9999 {
		return 0, false
	}
	return at.UnixMilli(), true
}
