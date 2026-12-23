package golden

import (
	"testing"
	"time"
	_ "time/tzdata" // 沒有安裝時區資料的測試映像也能核對 IANA 時區。
)

// TestUserTime 以相同的 UTC 毫秒核對 lib/userTime.ts 的三個函式。
// 不使用主機當地時間，也不改動程序的時鐘或時區。
func TestUserTime(t *testing.T) {
	cases := load[struct {
		Zone string
		MS   *int64
		Out  struct {
			Today, Month string
			Parts        map[string]*int
		}
	}](t, "user-time")
	if len(cases) != 2010 {
		t.Fatalf("user-time 有 %d 筆，應有 2,000 筆加 10 筆美西案例", len(cases))
	}
	zones := make(map[string]*time.Location)
	// 秋季回撥時，同一地區的兩個 UTC 時刻可能顯示相同鐘點。
	type instant struct {
		zone string
		ms   int64
	}
	seen := make(map[instant]bool, len(cases))
	for i, c := range cases {
		if c.MS == nil || c.Zone == "" || c.Zone == "Local" {
			t.Fatalf("第 %d 組缺少 UTC 毫秒或明確的時區", i)
		}
		key := instant{c.Zone, *c.MS}
		if seen[key] {
			t.Fatalf("第 %d 組重複的時區與時刻 %s %d", i, c.Zone, *c.MS)
		}
		seen[key] = true
		loc := zones[c.Zone]
		if loc == nil {
			var err error
			loc, err = time.LoadLocation(c.Zone)
			if err != nil {
				t.Fatalf("第 %d 組時區 %q 無法載入 %v", i, c.Zone, err)
			}
			zones[c.Zone] = loc
		}
		local := time.UnixMilli(*c.MS).In(loc)
		if today, month := local.Format(time.DateOnly), local.Format("2006-01"); today != c.Out.Today || month != c.Out.Month {
			t.Errorf("第 %d 組 %s %d 日期和月份為 %s %s，應為 %s %s", i, c.Zone, *c.MS, today, month, c.Out.Today, c.Out.Month)
		}
		parts := map[string]int{
			"year": local.Year(), "month": int(local.Month()), "day": local.Day(),
			"hour": local.Hour(), "minute": local.Minute(), "weekday": int(local.Weekday()),
		}
		if len(c.Out.Parts) != len(parts) {
			t.Fatalf("第 %d 組 %s 日期欄位數錯誤", i, c.Zone)
		}
		for name, got := range parts {
			want := c.Out.Parts[name]
			if want == nil {
				t.Fatalf("第 %d 組 %s 缺少 %s", i, c.Zone, name)
			}
			if got != *want {
				t.Errorf("第 %d 組 %s %d %s 為 %d，應為 %d", i, c.Zone, *c.MS, name, got, *want)
			}
		}
	}
}
