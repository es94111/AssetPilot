package stockapi

import (
	"context"
	"errors"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/upstream"
)

const (
	holidayURL     = "https://openapi.twse.com.tw/v1/holidaySchedule/holidaySchedule"
	holidayTTL     = 24 * time.Hour
	holidayBackoff = 5 * time.Minute // 失敗後這段時間內不重抓
	holidayTimeout = 8 * time.Second
)

// holidays 是台股休市日的快取，對應 fetchTwseHolidaySet。
//
// 抓取失敗時沿用上一次的內容，即使已經過期；從來沒有成功過就是空的，只避開週末。
type holidays struct {
	d     *core.Deps
	calls upstream.Once[map[string]bool]

	mu       sync.Mutex
	days     map[string]bool
	at       time.Time
	failedAt time.Time
}

// cached 回傳現在該用的內容，ok 為 false 時需要重新抓取。
func (h *holidays) cached() (days map[string]bool, ok bool) {
	h.mu.Lock()
	defer h.mu.Unlock()
	now := h.d.Now()
	fresh := h.days != nil && now.Sub(h.at) < holidayTTL
	return h.days, fresh || now.Sub(h.failedAt) < holidayBackoff
}

// load 取得休市日，會對外連線。內容是共用的，不要修改。
func (h *holidays) load(ctx context.Context) (map[string]bool, error) {
	if days, ok := h.cached(); ok {
		return days, nil
	}
	return h.calls.Do(ctx, "", func(ctx context.Context) (map[string]bool, error) {
		if days, ok := h.cached(); ok { // 前一次抓取可能剛好完成
			return days, nil
		}
		payload, err := upstream.GetJSON(ctx, h.d.HTTP, holidayTimeout, holidayURL,
			map[string]string{"Accept": "application/json", "User-Agent": "Mozilla/5.0"})
		var days map[string]bool
		if err == nil {
			days, err = parseHolidays(payload)
		}
		h.mu.Lock()
		defer h.mu.Unlock()
		if err != nil {
			h.failedAt = h.d.Now()
			h.d.Log.Warn("台股休市日查詢失敗", "err", err, "cause", errors.Unwrap(err))
			return h.days, nil
		}
		h.days, h.at, h.failedAt = days, h.d.Now(), time.Time{}
		return days, nil
	})
}

var rocDate = regexp.MustCompile(`^\d{7}$`)

func parseHolidays(payload any) (map[string]bool, error) {
	list, ok := payload.([]any)
	if !ok {
		return nil, errors.New("休市日的格式不正確")
	}
	days := map[string]bool{}
	for _, item := range list {
		if item == nil {
			return nil, errors.New("休市日的格式不正確")
		}
		fields, _ := item.(map[string]any)
		// 清單也包含「開始交易」與「最後交易」的日子，那兩天有開市。
		if name := text(fields["Name"]); strings.Contains(name, "開始交易") || strings.Contains(name, "最後交易") {
			continue
		}
		day := text(fields["Date"]) // 民國年，例如 1150101
		if !rocDate.MatchString(day) {
			continue
		}
		year, _ := strconv.Atoi(day[:3])
		days[strconv.Itoa(year+1911)+"-"+day[3:5]+"-"+day[5:]] = true
	}
	return days, nil
}

// text 對應 String(v || "")。
func text(v any) string {
	if !jsin.Truthy(v) {
		return ""
	}
	return jsin.Text(v)
}
