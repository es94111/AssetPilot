package backup

import (
	"math"
	"slices"
	"time"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/jsin"
)

// Restic 的備份條件與時段，對應 lib/resticBackupPolicy.ts。

var resticIntervals = []float64{1, 2, 3, 4, 6, 8, 12, 24}

type resticSettings struct {
	Enabled          bool  `json:"enabled"`
	IntervalHours    int64 `json:"intervalHours"`
	RetentionDays    int64 `json:"retentionDays"`
	MinimumSnapshots int64 `json:"minimumSnapshots"`
}

func settingsOf(row dbq.ResticBackupSetting) resticSettings {
	return resticSettings{row.Enabled, row.IntervalHours, row.RetentionDays, row.MinimumSnapshots}
}

// parseResticSettings 對應 parseResticBackupSettings，型別不符時不轉換，直接拒絕。
func parseResticSettings(body jsin.Body) (resticSettings, bool) {
	enabled, ok := body["enabled"].(bool)
	interval, _ := body["intervalHours"].(float64)
	if !ok || !slices.Contains(resticIntervals, interval) {
		return resticSettings{}, false
	}
	whole := func(name string, low, high float64) (int64, bool) {
		n, ok := body[name].(float64)
		return int64(n), ok && n == math.Trunc(n) && n >= low && n <= high
	}
	retention, ok := whole("retentionDays", 1, 3650)
	minimum, valid := whole("minimumSnapshots", 8, 10000)
	return resticSettings{enabled, int64(interval), retention, minimum}, ok && valid
}

// resticWindow 對應 resticBackupWindow。間隔都能整除 24，所以每天的時段固定從臺北時間零點起算。
func resticWindow(now, intervalHours int64) (current, next int64) {
	const taipei = int64(8 * time.Hour / time.Millisecond)
	interval := intervalHours * int64(time.Hour/time.Millisecond)
	current = (now+taipei)/interval*interval - taipei
	return current, current + interval
}
