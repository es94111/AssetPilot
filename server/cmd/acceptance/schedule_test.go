package main

import (
	"testing"
	"time"
)

func TestScheduleStart(t *testing.T) {
	for _, tc := range []struct {
		utc  string
		want time.Duration
	}{
		{"2026-12-25T20:59:30Z", 0}, // 臺北 04:59:30，跨整點仍在同一個日備份時段
		{"2026-12-25T15:59:30Z", 31 * time.Second},
		{"2026-12-25T16:00:00Z", time.Second},
		{"2026-12-25T16:00:01Z", 0},
	} {
		now, err := time.Parse(time.RFC3339, tc.utc)
		if err != nil {
			t.Fatal(err)
		}
		if got := scheduleDelay(now); got != tc.want {
			t.Errorf("%s 應等待 %s，得到 %s", tc.utc, tc.want, got)
		}
	}
}
