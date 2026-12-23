package imports

import (
	"fmt"
	"math/rand/v2"
	"testing"
)

// 帳戶沒有寫清楚的轉帳要盡量全部配對。每一題另外用標準的最大配對算出最多能配幾組，
// 並確認配成的每一組都合理：寫明的帳戶相同，轉出與轉入不是同一個帳戶。
func TestVaguePairsAreMaximal(t *testing.T) {
	r := rand.New(rand.NewPCG(61, 9))
	short, total := 0, 0
	for range 20_000 {
		accounts := []string{"", "", "甲", "乙", "丙", "丁"}[r.IntN(2) : 3+r.IntN(4)]
		var outs, ins []*half
		for i := range 2 + r.IntN(9) {
			h := &half{id: fmt.Sprint(i), kind: pick(r, "transfer_out", "transfer_in"), date: "2026-01-01", amount: 100, currency: "TWD", from: pick(r, accounts...), to: pick(r, accounts...)}
			if h.from != "" && h.from == h.to {
				continue
			}
			if h.kind == "transfer_out" {
				outs = append(outs, h)
			} else {
				ins = append(ins, h)
			}
		}
		possible := func(o, i *half) bool {
			agree := func(a, b string) bool { return a == "" || b == "" || a == b }
			differ := func(a, b string) bool { return a == "" || a != b }
			return agree(o.from, i.to) && agree(o.to, i.from) && differ(o.from, i.from) && differ(o.to, i.to)
		}
		owner := map[*half]*half{}
		var assign func(o *half, seen map[*half]bool) bool
		assign = func(o *half, seen map[*half]bool) bool {
			for _, i := range ins {
				if possible(o, i) && !seen[i] {
					seen[i] = true
					if owner[i] == nil || assign(owner[i], seen) {
						owner[i] = o
						return true
					}
				}
			}
			return false
		}
		best := 0
		for _, o := range outs {
			if assign(o, map[*half]bool{}) {
				best++
			}
		}
		pairTransfers(outs, ins)
		got := 0
		for _, o := range outs {
			for _, i := range ins {
				if o.linkedID != "" && o.linkedID == i.id {
					if got++; !possible(o, i) || i.linkedID != o.id {
						t.Fatalf("不合理的一組：%+v %+v", *o, *i)
					}
				}
			}
		}
		if total += best; got < best {
			short += best - got
		}
	}
	t.Logf("最多 %d 組，少配 %d 組", total, short)
	if short > 0 {
		t.Errorf("少配了 %d 組", short)
	}
}
