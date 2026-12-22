// Package config 讀取環境變數，語意與 Node 版一致。
package config

import (
	"fmt"
	"regexp"
	"strconv"
	"strings"
	"time"
)

var jsDuration = regexp.MustCompile(`(?i)^(-?(?:\d+)?\.?\d+) *(milliseconds?|msecs?|ms|seconds?|secs?|s|minutes?|mins?|m|hours?|hrs?|h|days?|d|weeks?|w|years?|yrs?|y)?$`)

// ParseJSDuration 解析 "7d"、"90d" 這類寫法。規則照 npm 的 ms 套件：
// 沒寫單位時是「毫秒」，不是秒。
func ParseJSDuration(s string) (time.Duration, error) {
	m := jsDuration.FindStringSubmatch(s)
	if m == nil || len(s) > 100 {
		return 0, fmt.Errorf("無法解析的時間長度 %q", s)
	}
	n, err := strconv.ParseFloat(m[1], 64)
	if err != nil {
		return 0, err
	}
	const day = 24 * time.Hour
	var unit time.Duration
	switch u := strings.ToLower(m[2]); {
	case u == "" || strings.HasPrefix(u, "ms") || strings.HasPrefix(u, "milli"):
		unit = time.Millisecond
	case strings.HasPrefix(u, "s"):
		unit = time.Second
	case strings.HasPrefix(u, "m"):
		unit = time.Minute
	case strings.HasPrefix(u, "h"):
		unit = time.Hour
	case strings.HasPrefix(u, "d"):
		unit = day
	case strings.HasPrefix(u, "w"):
		unit = 7 * day
	default:
		unit = 365*day + 6*time.Hour // ms 套件的一年是 365.25 天
	}
	return time.Duration(n * float64(unit)), nil
}
