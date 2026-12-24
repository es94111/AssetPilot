package imports

import (
	"fmt"
	"maps"
	"math/rand/v2"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// withoutFeeLink 去掉手續費的原交易，接不上原交易的手續費會變成一般支出。
func withoutFeeLink(rows []map[string]string) map[string]int {
	out := map[string]int{}
	for _, row := range rows {
		row = maps.Clone(row)
		delete(row, "手續費原交易")
		out[fmt.Sprint(row["類型"], " ", row)]++
	}
	return out
}

// 帳本與檔案各自少掉任意幾筆，檔案又改過幾列。不論怎麼配對，下面這些都要成立：
// 帳本原有的交易一個欄位都不變、連結是雙向的；每一種內容的筆數不少於帳本與檔案較多的那一邊，
// 收入與一般支出剛好相等，不會多；再匯入一次是 0 筆，也不改帳本。
func TestEveryRowEditedFile(t *testing.T) {
	for _, way := range []string{"改幾列", "兩邊各少幾筆", "改幾列又各少幾筆", "只有一半的轉帳"} {
		t.Run(way, func(t *testing.T) {
			t.Parallel()
			v := newTrip(t, testdb.New(t))
			r := rand.New(rand.NewPCG(630, uint64(len(way))))
			failed := 0
			for n := range 120 {
				user := fmt.Sprint("e", n)
				events := trickyLedger(v, r, user)
				rows := v.exportedRows(user)
				edit := way == "改幾列" || way == "改幾列又各少幾筆"
				if way != "改幾列" {
					var gone []string
					for _, event := range events {
						if r.IntN(3) == 0 {
							gone = append(gone, event...)
						}
					}
					removeRows(v, gone)
					kept := rows[:0]
					for _, row := range rows {
						if way == "只有一半的轉帳" && row["類型"] == "轉入" || r.IntN(5) == 0 {
							continue
						}
						kept = append(kept, row)
					}
					rows = kept
				}
				for _, row := range rows {
					if !edit || r.IntN(4) > 0 {
						continue
					}
					switch r.IntN(3) {
					case 0:
						row["備註"] += "改"
					case 1:
						row["日期"] = "2026-01-03"
					case 2:
						if row["幣別"] == "TWD" {
							row["金額"], row["原始金額"], row["台幣金額"] = "77", "77", "77"
						}
					}
				}
				before, had := storedRows(v, user), withoutFeeLink(v.exportedRows(user))
				imported := v.importRows(user, rows)
				after, has := storedRows(v, user), withoutFeeLink(v.exportedRows(user))
				problems := brokenRules(before, after)
				want := withoutFeeLink(rows)
				for content := range has {
					least := max(want[content], had[content])
					transfer := content[:6] == "轉出" || content[:6] == "轉入" || strings.Contains(content, "國外刷卡手續費") // 原交易不同的手續費不算重複
					if has[content] < least || !transfer && has[content] > least || transfer && has[content] > want[content]+had[content] {
						problems = append(problems, fmt.Sprintf("帳本 %d 筆、檔案 %d 筆，匯入後 %d 筆：%s", had[content], want[content], has[content], content))
					}
				}
				for content := range want {
					if has[content] == 0 {
						problems = append(problems, "沒有匯入："+content)
					}
				}
				if again := v.importRows(user, rows); again != 0 || !maps.Equal(after, storedRows(v, user)) {
					problems = append(problems, fmt.Sprintf("第一次匯入 %d 筆，再匯入一次多出 %d 筆，或改了帳本", imported, again))
				}
				if len(problems) > 0 {
					if failed++; failed <= 3 {
						t.Errorf("第 %d 本：\n%s", n, firstLines(problems))
					}
				}
			}
			t.Logf("120 本裡有 %d 本不同", failed)
		})
	}
}

// 舊版的檔案少了幾欄。匯入自己的帳本仍然是 0 筆；匯入空帳本之後再匯入一次也是 0 筆，餘額和原本相同。
func TestEveryRowOldColumns(t *testing.T) {
	for name, columns := range map[string][]string{
		"沒有手續費原交易": {"手續費原交易"}, "沒有轉入帳戶": {"轉入帳戶", "手續費原交易"}, "沒有台幣金額": {"台幣金額"},
		"v6 早期": {"轉入帳戶", "手續費原交易", "標籤", "排除統計", "匯兌手續費"},
		"v5":    {"轉入帳戶", "手續費原交易", "標籤", "排除統計", "匯兌手續費", "幣別", "原始金額", "匯率", "台幣金額"},
	} {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			v := newTrip(t, testdb.New(t))
			r := rand.New(rand.NewPCG(631, uint64(len(name))))
			failed := 0
			for n := range 60 {
				user, empty := fmt.Sprint("o", n), fmt.Sprint("o", n, "-new")
				trickyLedger(v, r, user)
				testdb.User(t, v.s, empty)
				v.move(user, empty, "accounts", "categories")
				rows := v.exportedRows(user)
				for _, row := range rows {
					for _, c := range columns {
						delete(row, c)
					}
				}
				before, total := storedRows(v, user), v.balances(user)
				own := v.importRows(user, rows)
				problems := brokenRules(before, storedRows(v, user))
				if own != 0 {
					problems = append(problems, fmt.Sprintf("匯入自己的帳本多出 %d 筆", own))
				}
				v.importRows(empty, rows)
				after := storedRows(v, empty)
				problems = append(problems, brokenRules(nil, after)...)
				if got := v.balances(empty); got != total {
					problems = append(problems, "餘額 "+total+" 變成 "+got)
				}
				if again := v.importRows(empty, rows); again != 0 || !maps.Equal(after, storedRows(v, empty)) {
					problems = append(problems, fmt.Sprintf("再匯入一次多出 %d 筆，或改了帳本", again))
				}
				if len(problems) > 0 {
					if failed++; failed <= 2 {
						t.Errorf("第 %d 本：\n%s", n, firstLines(problems))
					}
				}
			}
			t.Logf("60 本裡有 %d 本不同", failed)
		})
	}
}
