package imports

import (
	"encoding/json"
	"fmt"
	"runtime"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 最壞情況的時間要大約和列數成正比：4 倍的資料不能花到 10 倍時間。改成 5,000 與 20,000 列可以量出實際上限。
func TestWorstCases(t *testing.T) {
	day := func(m map[string]string) map[string]string {
		for k, v := range map[string]string{"日期": "2026-01-01", "金額": "100", "台幣金額": "100"} {
			if m[k] == "" {
				m[k] = v
			}
		}
		return m
	}
	half := func(i, n int) string { return map[bool]string{true: "轉出", false: "轉入"}[i < n/2] }
	cases := map[string]func(i, n int) map[string]string{
		"同日同額轉帳，帳戶都相同": func(i, n int) map[string]string {
			if i < n/2 {
				return day(map[string]string{"類型": "轉出", "帳戶": "甲", "轉入帳戶": "乙"})
			}
			return day(map[string]string{"類型": "轉入", "帳戶": "乙", "轉入帳戶": "甲"})
		},
		"同日同額轉帳，沒有寫帳戶": func(i, n int) map[string]string { return day(map[string]string{"類型": half(i, n)}) },
		"同日同額轉帳，全部配不到": func(i, n int) map[string]string {
			return day(map[string]string{"類型": half(i, n), "帳戶": "甲", "轉入帳戶": "乙"})
		},
		"全部新分類": func(i, _ int) map[string]string {
			return day(map[string]string{"類型": "支出", "分類": fmt.Sprintf("上層%d > 分類%d", i, i)})
		},
		"全部新帳戶": func(i, _ int) map[string]string {
			return day(map[string]string{"類型": "支出", "帳戶": fmt.Sprint("帳戶", i)})
		},
		"全部新標籤": func(i, _ int) map[string]string {
			return day(map[string]string{"類型": "支出", "標籤": fmt.Sprint("標籤", i)})
		},
		"同日同額國外消費與手續費": func(i, n int) map[string]string {
			if i < n/2 {
				return day(map[string]string{"類型": "支出", "帳戶": "卡", "幣別": "USD", "原始金額": "3"})
			}
			return day(map[string]string{"類型": "支出", "帳戶": "卡", "手續費原交易": "USD 3"})
		},
		"手續費都接不上": func(i, n int) map[string]string {
			if i < n/2 {
				return day(map[string]string{"類型": "支出", "帳戶": "卡", "幣別": "USD", "原始金額": "3", "匯兌手續費": "7"})
			}
			return day(map[string]string{"類型": "支出", "帳戶": "卡", "手續費原交易": "USD 3"})
		},
	}
	for name, row := range cases {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			s := testdb.New(t)
			d := newDeps(s)
			took := map[int]time.Duration{}
			for _, n := range []int{2000, 8000} {
				user := fmt.Sprint("u", n)
				testdb.User(t, s, user)
				rows := make([]map[string]string, n)
				for i := range rows {
					rows[i] = row(i, n)
				}
				body, err := json.Marshal(map[string]any{"rows": rows, "autoCreate": true})
				if err != nil {
					t.Fatal(err)
				}
				var before, after runtime.MemStats
				runtime.ReadMemStats(&before)
				start := time.Now()
				got := send(t, d, "transactions", user, string(body))
				took[n] = time.Since(start)
				runtime.ReadMemStats(&after)
				start = time.Now()
				again := send(t, d, "transactions", user, string(body))
				t.Logf("%d 列 %v，再匯入一次 %v，配置 %d MB（含其他同時進行的測試），匯入 %v、再匯入 %v", n, took[n].Round(time.Millisecond),
					time.Since(start).Round(time.Millisecond), (after.TotalAlloc-before.TotalAlloc)>>20, got.Body["imported"], again.Body["imported"])
				if got.Status != 200 || again.Status != 200 {
					t.Errorf("回應 %d、%d：%v", got.Status, again.Status, got.Body)
				}
			}
			if took[8000] > 10*took[2000] && took[8000] > 2*time.Second {
				t.Errorf("4 倍的資料用了 %.1f 倍的時間", float64(took[8000])/float64(took[2000]))
			}
		})
	}
}
