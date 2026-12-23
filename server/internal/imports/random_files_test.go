package imports

import (
	"fmt"
	"math/rand/v2"
	"slices"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 每一種匯入方式的結果都要和模型相同，之後再匯入全部是 0 筆。
func TestRandomFiles(t *testing.T) {
	v := newTrip(t, testdb.New(t))
	for _, way := range []string{"一次", "打亂", "兩個檔案", "先有一部分", "Excel"} {
		t.Run(way, func(t *testing.T) {
			v := trip{t, v.s, v.a}
			r := rand.New(rand.NewPCG(61, uint64(len(way))))
			failed := 0
			for n := range 60 {
				user := fmt.Sprint(way, n)
				testdb.User(t, v.s, user)
				all := randomEntries(r, 4+r.IntN(14))
				files := [][]entry{slices.Clone(all)}
				switch way {
				case "打亂", "Excel":
					r.Shuffle(len(files[0]), func(i, j int) { files[0][i], files[0][j] = files[0][j], files[0][i] })
				case "兩個檔案", "先有一部分":
					files = [][]entry{nil, nil}
					where := map[string]bool{} // 內容完全相同的放在同一個檔案，否則依規則會當成重複
					for _, e := range all {
						key := fmt.Sprint(e.date, e.kind, e.account, e.to, e.category, e.amount, e.note)
						if _, ok := where[key]; !ok {
							where[key] = r.IntN(2) == 1
						}
						second := where[key] || e.fee // 手續費不能比原交易早匯入，這是已經決定的規則
						files[map[bool]int{true: 1}[second]] = append(files[map[bool]int{true: 1}[second]], e)
					}
					if way == "先有一部分" {
						files[1] = slices.Clone(all)
					}
					for _, f := range files {
						r.Shuffle(len(f), func(i, j int) { f[i], f[j] = f[j], f[i] })
					}
				}
				for _, f := range files {
					if len(f) > 0 {
						v.importEntries(user, f, all, way == "Excel", r)
					}
				}
				bad := differences(describeEntries(all), describeEntries(readEntries(v, user)))
				if len(bad) > 0 {
					if failed++; failed <= 4 {
						t.Errorf("第 %d 本：%d 處不同（+ 是多出來的，- 是少掉的）\n%v", n, len(bad), firstLines(bad))
					}
				}
				if again := v.importEntries(user, all, all, false, r); again["imported"] != 0.0 {
					t.Errorf("第 %d 本重複匯入多出 %v 筆", n, again["imported"])
				}
			}
			if failed > 0 {
				t.Errorf("60 本裡有 %d 本不同", failed)
			}
		})
	}
}

func firstLines(list []string) (out string) {
	for _, s := range list[:min(len(list), 12)] {
		out += "    " + s + "\n"
	}
	return out
}
