// Package usertime 以使用者的時區計算日期與時刻，對應 lib/userTime.ts、
// lib/taipeiTime.ts 與 lib/calendarDates.ts。
//
// 所有函式都由呼叫端傳入目前時間（通常是 d.Now()），這裡不讀系統時間。
package usertime

import (
	_ "embed"
	"fmt"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"time"
	_ "time/tzdata" // 主機沒有安裝時區資料時使用內嵌的版本，可能比主機的舊
)

// Taipei 是沒有設定使用者時區時的預設值。lib/taipeiTime.ts 就是固定傳入這個時區。
const Taipei = "Asia/Taipei"

// zones.txt 是 Node 的 Intl 接受的時區名稱。Node 不分大小寫，Go 載入時區則區分大小寫，
// 所以需要這份對照。「別名=名稱」是 Go 的時區資料沒有、但 Node 仍接受的舊名稱。
//
//go:embed zones.txt
var zoneNames string

var zones = sync.OnceValue(func() map[string]string {
	m := map[string]string{}
	for _, line := range strings.Fields(zoneNames) {
		alias, name, ok := strings.Cut(line, "=")
		if !ok {
			name = alias
		}
		m[strings.ToLower(alias)] = name
	}
	return m
})

// ECMAScript 接受 +08、+0800、+08:00，負號也可以是 U+2212。
var utcOffset = regexp.MustCompile(`^([+\-\x{2212}])([01]\d|2[0-3])(?::?([0-5]\d))?$`)

var loaded sync.Map // 名稱 → *time.Location，避免每次請求重新解析時區檔

// Location 載入時區，接受的名稱與 Node 的 Intl.DateTimeFormat 相同，只少了
// SystemV/ 開頭的 13 個舊名稱（Go 沒有它們凍結在舊制的夏令時間）。空字串代表台北時間。
// 無效的名稱回傳錯誤，對應 Node 丟出的 RangeError。
func Location(tz string) (*time.Location, error) {
	if tz == "" {
		tz = Taipei
	}
	if m := utcOffset.FindStringSubmatch(tz); m != nil {
		hours, _ := strconv.Atoi(m[2])
		minutes, _ := strconv.Atoi(m[3])
		seconds := (hours*60 + minutes) * 60
		if m[1] != "+" {
			seconds = -seconds
		}
		return time.FixedZone(tz, seconds), nil
	}
	name, ok := zones()[strings.ToLower(tz)]
	if !ok {
		return nil, fmt.Errorf("不支援的時區 %q", tz)
	}
	if loc, ok := loaded.Load(name); ok {
		return loc.(*time.Location), nil
	}
	loc, err := time.LoadLocation(name)
	if err != nil {
		return nil, err
	}
	loaded.Store(name, loc)
	return loc, nil
}

var (
	offsetLike   = regexp.MustCompile(`^(?:UTC|GMT)[+\-]\d`)
	abbreviation = regexp.MustCompile(`^[A-Z]{2,5}$`)
)

// ValidZone 對應 isValidIanaTimezone，用來檢查使用者送來的時區設定。
// 比 Location 嚴格，另外拒絕 PST、UTC+8 這類縮寫。
func ValidZone(tz string) bool {
	if tz == "" || offsetLike.MatchString(tz) {
		return false
	}
	if abbreviation.MatchString(tz) && tz != "UTC" && tz != "GMT" {
		return false
	}
	_, err := Location(tz)
	return err == nil
}
