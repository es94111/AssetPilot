package usertime

import (
	"archive/zip"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"
)

func at(t *testing.T, s string) time.Time {
	t.Helper()
	v, err := time.Parse(time.RFC3339, s)
	if err != nil {
		t.Fatal(err)
	}
	return v
}

// 對應 tests/lib/userTime.test.ts 的 isValidIanaTimezone。
func TestValidZone(t *testing.T) {
	for tz, want := range map[string]bool{
		"Asia/Taipei": true, "America/Los_Angeles": true, "Europe/London": true, "Pacific/Auckland": true, "UTC": true,
		"PST": false, "UTC+8": false, "": false,
	} {
		if got := ValidZone(tz); got != want {
			t.Errorf("ValidZone(%q) = %v", tz, got)
		}
	}
}

// 對應 todayInUserTz、monthInUserTz 與日光節約邊界。
func TestTodayAndMonth(t *testing.T) {
	const la = "America/Los_Angeles"
	for _, c := range []struct{ now, tz, day string }{
		{"2026-05-01T06:30:00Z", la, "2026-04-30"},
		{"2026-05-01T06:30:00Z", "Asia/Taipei", "2026-05-01"},
		{"2026-05-01T07:30:00Z", la, "2026-05-01"},
		{"2026-03-08T10:30:00Z", la, "2026-03-08"},
		{"2026-11-01T08:30:00Z", la, "2026-11-01"},
		{"2026-04-04T13:30:00Z", "Pacific/Auckland", "2026-04-05"},
		{"2026-12-31T16:30:00Z", "Asia/Taipei", "2027-01-01"},
		{"2026-12-31T16:30:00Z", "", "2027-01-01"}, // 沒有設定時區時用台北
	} {
		day, err := Today(at(t, c.now), c.tz)
		if err != nil || day != c.day {
			t.Errorf("Today(%s, %s) = %s, %v，應為 %s", c.now, c.tz, day, err, c.day)
		}
		if month, err := Month(at(t, c.now), c.tz); err != nil || month != c.day[:7] {
			t.Errorf("Month(%s, %s) = %s, %v", c.now, c.tz, month, err)
		}
	}
	if _, err := Today(at(t, "2026-05-01T00:00:00Z"), "not/a-timezone"); err == nil {
		t.Error("無效的時區應回傳錯誤")
	}
}

func TestParts(t *testing.T) {
	ref := at(t, "2026-04-30T07:30:00Z")
	for tz, want := range map[string]TimeParts{
		"Asia/Taipei":         {2026, 4, 30, 15, 30, 4},
		"America/Los_Angeles": {2026, 4, 30, 0, 30, 4},
	} {
		if got, err := Parts(ref, tz); err != nil || got != want {
			t.Errorf("Parts(%s) = %+v, %v", tz, got, err)
		}
	}
}

// 對應 isFutureDateForTz 與 taipeiTime.ts。
func TestIsFuture(t *testing.T) {
	for _, c := range []struct {
		now, tz, date string
		want          bool
	}{
		{"2026-05-01T07:30:00Z", "America/Los_Angeles", "2026-04-30", false},
		{"2026-05-01T07:30:00Z", "America/Los_Angeles", "2026-05-01", false},
		{"2026-05-01T07:30:00Z", "America/Los_Angeles", "2026-05-02", true},
		{"2026-05-01T06:30:00Z", "America/Los_Angeles", "2026-05-01", true},
		{"2026-05-01T06:30:00Z", "Asia/Taipei", "2026-05-01", false},
		{"2026-05-01T06:30:00Z", "Asia/Taipei", "2026-05-02", true},
		{"2026-05-01T06:30:00Z", "Asia/Taipei", "2099-02-30", false},
	} {
		now := at(t, c.now)
		if got, err := IsFuture(now, c.tz, c.date); err != nil || got != c.want {
			t.Errorf("IsFuture(%s, %s, %s) = %v, %v", c.now, c.tz, c.date, got, err)
		}
		if c.tz == Taipei && IsFutureInTaipei(now, c.date) != c.want {
			t.Errorf("IsFutureInTaipei(%s, %s) 應為 %v", c.now, c.date, c.want)
		}
	}
	now := at(t, "2026-12-31T16:30:00Z")
	if TodayInTaipei(now) != "2027-01-01" || MonthInTaipei(now) != "2027-01" {
		t.Error("台北的日期或月份錯誤")
	}
	if ISO(now) != "2026-12-31T16:30:00.000Z" || ISOMillis(1745000000000) != "2025-04-18T18:13:20.000Z" {
		t.Error("ISO 時間格式錯誤")
	}
}

// Node 會接受、這裡刻意拒絕的輸入。
func TestStricterThanNode(t *testing.T) {
	for _, s := range []string{"Apr 29 2026", "2026-04-29T07:30", "2026-02-30T00:00:00Z", "2026-04-29 07:30:00+08"} {
		if got, err := ParseISO(s); err == nil {
			t.Errorf("ParseISO(%q) = %s，應拒絕", s, got)
		}
	}
	if ValidZone("SystemV/PST8PDT") {
		t.Error("SystemV/ 舊名稱應拒絕")
	}
}

// 對應 tests/lib/calendar.test.ts 的日期區間、閏日與換月。
func TestCalendarDates(t *testing.T) {
	month, _ := RangeFor("2026-10-06", MonthView)
	if month != (CalendarRange{"2026-09-27", "2026-11-07"}) || len(month.Dates()) != 42 {
		t.Errorf("月檢視區間錯誤 %+v", month)
	}
	week, _ := RangeFor("2026-10-06", WeekView)
	if got := week.Dates(); week != (CalendarRange{"2026-10-04", "2026-10-10"}) || len(got) != 7 || got[2] != "2026-10-06" {
		t.Errorf("週檢視區間錯誤 %+v", week)
	}
	if got := (CalendarRange{"2020-01-01", "2026-01-01"}).Dates(); len(got) != 43 {
		t.Errorf("最多列出 43 天，得到 %d 天", len(got))
	}
	if got := (CalendarRange{"2026-10-12", "2026-10-06"}).Dates(); len(got) != 0 {
		t.Errorf("頭尾顛倒的區間應為空，得到 %v", got)
	}
	if _, ok := RangeFor("2026-10-06", "year"); ok {
		t.Error("不支援的檢視方式應回傳 false")
	}
	if got, _ := ShiftAnchor("2026-01-31", MonthView, 1); got != "2026-02-01" {
		t.Errorf("下個月應為 2026-02-01，得到 %s", got)
	}
}

// Go 升級時區資料後，新增的時區要一起加進 zones.txt，否則使用者選了會被拒絕。
func TestZoneListMatchesGo(t *testing.T) {
	root, err := exec.CommandContext(t.Context(), "go", "env", "GOROOT").Output()
	if err != nil {
		t.Fatal(err)
	}
	archive, err := zip.OpenReader(filepath.Join(strings.TrimSpace(string(root)), "lib/time/zoneinfo.zip"))
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = archive.Close() }()
	var want []string
	for _, f := range archive.File {
		if !strings.HasSuffix(f.Name, "/") && f.Name != "Factory" { // Factory 代表未設定，Node 也拒絕
			want = append(want, f.Name)
		}
	}
	var got []string
	for _, line := range strings.Fields(zoneNames) {
		name, _, alias := strings.Cut(line, "=")
		if !alias {
			got = append(got, name)
		}
		if _, err := Location(name); err != nil {
			t.Errorf("%s 無法載入：%v", name, err)
		}
	}
	slices.Sort(want)
	slices.Sort(got)
	if !slices.Equal(got, want) {
		t.Errorf("zones.txt 有 %d 個名稱，Go 的時區資料有 %d 個", len(got), len(want))
	}
}
