package statsreport_test

import (
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 審查 75：v6 只在本人打開網站時檢查，現在每分鐘檢查，推算當地午夜的一小時誤差就會變成重複寄或漏寄。
// 澳洲與紐西蘭調整夏令時間的那一天，每日報表仍然要剛好一封。
func TestReview75DailyReportOnceOnClockChange(t *testing.T) {
	for _, c := range []struct {
		name         string
		last         time.Time // 上一次寄出的時間
		from         time.Time // 雪梨時間的前一刻
		hour, minute int
		hours, want  int
	}{
		{"撥慢那天 00:00 的報表只寄一封", time.Date(2027, 4, 2, 13, 0, 0, 0, time.UTC), time.Date(2027, 4, 3, 12, 59, 0, 0, time.UTC), 0, 0, 3, 1},
		{"撥快那天 23:30 的報表不能漏掉", time.Date(2027, 10, 1, 13, 30, 0, 0, time.UTC), time.Date(2027, 10, 2, 13, 29, 0, 0, time.UTC), 23, 30, 24, 2},
	} {
		t.Run(c.name, func(t *testing.T) {
			db := testdb.New(t)
			users(t, db)
			s := open(t, db, nil)
			schedule(t, db, "d", "u1", "daily")
			testdb.Exec(t, db, "UPDATE users SET timezone = 'Australia/Sydney' WHERE id = 'u1'")
			testdb.Exec(t, db, "UPDATE report_schedules SET hour = $1, minute = $2, last_run = $3", c.hour, c.minute, c.last.UnixMilli())
			s.ms.Store(c.from.UnixMilli())
			for range c.hours * 60 { // 背景排程每分鐘一次
				if err := s.service().RunAll(t.Context()); err != nil {
					t.Fatal(err)
				}
				s.ms.Add(time.Minute.Milliseconds())
			}
			if n := len(s.sent()); n != c.want {
				t.Errorf("寄了 %d 封，應為 %d 封", n, c.want)
			}
		})
	}
}
