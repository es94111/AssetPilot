package statsreport

import (
	"encoding/json"
	"io"
	"math"
	"net/http"
	"regexp"
	"slices"
	"strconv"

	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/store"
)

const maxBody = 1 << 20

func badRequest(text string) error { return httpapi.Reject(http.StatusBadRequest, text) }

// checkDelivery 對應 reportDeliveryInputError。
func checkDelivery(body jsin.Body) error {
	if v, ok := body["notifyLine"]; ok && v != false {
		return badRequest("LINE 報表已停止提供")
	}
	for _, name := range []string{"notifyEmail", "enabled"} {
		if v, ok := body[name]; ok {
			if _, isBool := v.(bool); !isBool {
				return badRequest(name + " 必須為布林值")
			}
		}
	}
	return nil
}

var leadingInt = regexp.MustCompile(`^[+-]?[0-9]+`)

// clampInt 對應路由裡的 clampInt：Number.parseInt 後限制範圍，看不懂的內容用 fallback。
func clampInt(value any, low, high, fallback int64) int64 {
	var text string
	switch v := value.(type) {
	case string:
		text = jsin.Trim(v)
	case float64:
		text = string(store.JSNumber(v))
	}
	n, err := strconv.ParseFloat(leadingInt.FindString(text), 64)
	if err != nil || math.IsInf(n, 0) {
		return fallback
	}
	return int64(min(float64(high), max(float64(low), n)))
}

func validFreq(freq string) bool { return slices.Contains([]string{daily, weekly, monthly}, freq) }

func flag(on bool) int64 {
	if on {
		return 1
	}
	return 0
}

// legacySchedule 對應 LegacyReportScheduleState。
type legacySchedule struct {
	Freq       string   `json:"freq"`
	Hour       int64    `json:"hour"`
	Weekday    int64    `json:"weekday"`
	DayOfMonth int64    `json:"dayOfMonth"`
	UserIDs    []string `json:"userIds"`
}

// maxTargets 對應 REPORT_SCHEDULE_MAX_TARGETS。
const maxTargets = 50

// readAny 對應 request.json()，讀不懂時是 nil。物件以外的內容也要分辨得出來，所以不用 jsin.Read。
func readAny(r io.Reader) any {
	b, err := io.ReadAll(io.LimitReader(r, maxBody))
	var out any
	if err != nil || json.Unmarshal(b, &out) != nil {
		return nil
	}
	return out
}

// parseLegacy 對應 parseLegacyReportScheduleUpdate：省略的欄位保留現值，提供的值嚴格檢查。
// listed 表示明確提供了 userIds，只有這時才可以停用沒有列出的人。
func parseLegacy(input any, current legacySchedule) (next legacySchedule, listed bool, err error) {
	body, ok := input.(map[string]any)
	if !ok {
		return next, false, badRequest("請求內容必須為 JSON 物件")
	}
	next = current
	provided := false
	if v, ok := body["freq"]; ok {
		freq, _ := v.(string)
		if freq != "off" && !validFreq(freq) {
			return next, false, badRequest("freq 必須為 off、daily、weekly 或 monthly")
		}
		next.Freq, provided = freq, true
	}
	for _, f := range []struct {
		name      string
		low, high int64
		to        *int64
	}{{"hour", 0, 23, &next.Hour}, {"weekday", 0, 6, &next.Weekday}, {"dayOfMonth", 1, 28, &next.DayOfMonth}} {
		v, ok := body[f.name]
		if !ok {
			continue
		}
		n, isNumber := v.(float64)
		if !isNumber || n != math.Trunc(n) || n < float64(f.low) || n > float64(f.high) {
			return next, false, badRequest(f.name + " 必須為 " + strconv.FormatInt(f.low, 10) + " ~ " + strconv.FormatInt(f.high, 10) + " 的整數")
		}
		*f.to, provided = int64(n), true
	}
	if v, ok := body["userIds"]; ok {
		list, isList := v.([]any)
		clean := []string{}
		for _, item := range list {
			id, isText := item.(string)
			if !isText {
				isList = false
				break
			}
			if id = jsin.Trim(id); id != "" && !slices.Contains(clean, id) {
				clean = append(clean, id)
			}
		}
		if !isList {
			return next, false, badRequest("userIds 必須為字串陣列")
		}
		if len(clean) > maxTargets {
			return next, false, badRequest("單次最多指定 " + strconv.Itoa(maxTargets) + " 位使用者")
		}
		next.UserIDs, listed, provided = clean, true, true
	}
	if !provided {
		return next, false, badRequest("必須提供至少一個要更新的排程欄位")
	}
	return next, listed, nil
}
