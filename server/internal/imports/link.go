package imports

import (
	"cmp"
	"math"
	"slices"
)

type importWarning struct {
	Row    int    `json:"row"`
	Type   string `json:"type"`
	Reason string `json:"reason"`
}

// route 是一次轉帳的條件。用不到的欄位留空白。
type route struct {
	date, from, to, note string
	amount               float64
}

// pairTransfers 連結轉出與轉入，兩份清單都是還沒連結的。先配條件最完整的，後面的才不會搶走唯一的對象：
//
//  1. 日期、金額、兩邊的帳戶與備註都相同。
//  2. 同上，但不看備註。
//  3. 兩邊的帳戶都寫明、幣別不同，金額只差換算的捨入，見 pairAcrossCurrency。
//  4. 日期與金額相同，帳戶沒有寫清楚的，見 pairVague。
func pairTransfers(outs, ins []*half) {
	if len(outs) == 0 || len(ins) == 0 {
		return
	}
	noNote := func(*half) string { return "" }
	for _, note := range []func(*half) string{func(h *half) string { return h.note }, noNote} {
		exact := map[route][]*half{}
		for _, i := range ins {
			if routed(i) {
				k := route{i.date, i.to, i.from, note(i), i.amount}
				exact[k] = append(exact[k], i)
			}
		}
		for _, o := range outs {
			k := route{o.date, o.from, o.to, note(o), o.amount}
			if list := exact[k]; routed(o) && len(list) > 0 {
				link(o, list[0])
				exact[k] = list[1:]
			}
		}
	}
	for _, note := range []func(*half) string{func(h *half) string { return h.note }, noNote} {
		pairAcrossCurrency(outs, ins, note)
	}
	days := map[route]*vague{}
	var order []*vague
	for _, list := range [][]*half{outs, ins} {
		for _, h := range list {
			if h.linkedID != "" {
				continue
			}
			k := route{date: h.date, amount: h.amount}
			if days[k] == nil {
				days[k] = &vague{}
				order = append(order, days[k])
			}
			days[k].add(h)
		}
	}
	for _, v := range order {
		v.pair()
	}
}

// routed 代表還沒連結，而且兩邊的帳戶都寫明、不是同一個。
func routed(h *half) bool { return h.linkedID == "" && h.from != "" && h.to != "" && h.from != h.to }

// pairAcrossCurrency 連結幣別不同的兩筆，例如台幣銀行還美元信用卡。
//
// 還款時先把台幣換成外幣並捨入到小數第 2 位，再乘回匯率（見 accounts.ComputeRepayment 與 rates.Convert），
// 所以外幣最多差 0.005，換成台幣最多差 0.005 × 匯率，台幣本身捨入再差 0.005。超過就不是同一次轉帳。
func pairAcrossCurrency(outs, ins []*half, note func(*half) string) {
	type sides struct{ outs, ins []*half }
	routes := map[route]*sides{}
	at := func(k route) *sides {
		if routes[k] == nil {
			routes[k] = &sides{}
		}
		return routes[k]
	}
	for _, o := range outs {
		if routed(o) {
			s := at(route{o.date, o.from, o.to, note(o), 0})
			s.outs = append(s.outs, o)
		}
	}
	for _, i := range ins {
		if routed(i) {
			s := at(route{i.date, i.to, i.from, note(i), 0})
			s.ins = append(s.ins, i)
		}
	}
	byAmount := func(a, b *half) int { return cmp.Compare(a.amount, b.amount) }
	for _, s := range routes {
		if len(s.outs) == 0 || len(s.ins) == 0 {
			continue
		}
		slices.SortStableFunc(s.outs, byAmount)
		slices.SortStableFunc(s.ins, byAmount)
		for o, i := 0, 0; o < len(s.outs) && i < len(s.ins); {
			a, b := s.outs[o], s.ins[i]
			switch limit := 0.005*max(rateOf(a), rateOf(b)) + 0.005 + 1e-6; {
			case a.currency != b.currency && math.Abs(a.amount-b.amount) <= limit:
				link(a, b)
				o, i = o+1, i+1
			case a.amount < b.amount:
				o++
			default:
				i++
			}
		}
	}
}

// rateOf 是這一筆的匯率，由台幣與原幣金額算出來。台幣是 1。
func rateOf(h *half) float64 {
	if !h.foreign() || !(h.original > 0) {
		return 1
	}
	return h.amount / h.original
}

// kin 是帳戶寫法相同的幾筆，它們能配的對象也相同。
type kin struct {
	from, to string
	list     []*half // 依檔案的先後
	options  int     // 一開始有幾個對象可以配
	order    int     // 出現的先後
}

func (k *kin) empty() bool {
	for len(k.list) > 0 && k.list[0].linkedID != "" {
		k.list = k.list[1:]
	}
	return len(k.list) == 0
}

// side 是同一天、同金額的轉出或轉入。轉入的 from、to 先對調，兩邊就能直接比對。
type side struct {
	kins   map[[2]string]*kin
	count  map[[2]string]int // 每種帳戶有幾筆，anything 代表不限
	byFrom map[string][]*kin
	byTo   map[string][]*kin
	all    []*kin
}

// vague 連結同一天、同金額，但帳戶沒有寫清楚的。舊檔案沒有「轉入帳戶」，甚至沒有「帳戶」。
//
// 兩邊都寫了的帳戶要相同，而且轉出與轉入不能是同一個帳戶。先處理可以選的對象最少的，
// 沒有寫清楚的一列才不會搶走別列唯一的對象。帳戶寫法相同的合成一組計算，2 萬列都在同一天也不會變成兩兩比對。
type vague struct{ outs, ins side }

func (v *vague) add(h *half) {
	s, from, to := &v.outs, h.from, h.to
	if h.kind == "transfer_in" {
		s, from, to = &v.ins, h.to, h.from
	}
	if s.kins == nil {
		*s = side{map[[2]string]*kin{}, map[[2]string]int{}, map[string][]*kin{}, map[string][]*kin{}, nil}
	}
	k := s.kins[[2]string{from, to}]
	if k == nil {
		k = &kin{from: from, to: to, order: len(s.all)}
		s.kins[[2]string{from, to}] = k
		s.all = append(s.all, k)
	}
	k.list = append(k.list, h)
	for _, a := range []string{from, anything} {
		for _, b := range []string{to, anything} {
			s.count[[2]string{a, b}]++
		}
	}
}

// options 算出 k 在 s 裡有幾個對象，不必逐一比對。
func (s *side) options(k *kin) (n int) {
	from, to := []string{k.from, ""}, []string{k.to, ""}
	if k.from == "" {
		from = []string{anything}
	}
	if k.to == "" {
		to = []string{anything}
	}
	for _, a := range from {
		for _, b := range to {
			n += s.count[[2]string{a, b}]
		}
	}
	// 對象的另一個帳戶和自己相同的不能配，見 fits。
	if k.from == "" && k.to != "" {
		n -= s.count[[2]string{k.to, k.to}] + s.count[[2]string{k.to, ""}]
	}
	if k.to == "" && k.from != "" {
		n -= s.count[[2]string{k.from, k.from}] + s.count[[2]string{"", k.from}]
	}
	return n
}

// fits 判斷兩種寫法可不可能是同一次轉帳。
func (k *kin) fits(o *kin) bool {
	agree := func(a, b string) bool { return a == "" || b == "" || a == b }
	from, to := cmp.Or(k.from, o.from), cmp.Or(k.to, o.to)
	return agree(k.from, o.from) && agree(k.to, o.to) && (from == "" || from != to)
}

func (v *vague) pair() {
	if len(v.outs.all) == 0 || len(v.ins.all) == 0 {
		return
	}
	fewest := func(a, b *kin) int { return cmp.Or(cmp.Compare(a.options, b.options), cmp.Compare(a.order, b.order)) }
	for _, s := range [][2]*side{{&v.outs, &v.ins}, {&v.ins, &v.outs}} {
		for _, k := range s[0].all {
			k.options = s[1].options(k)
		}
		slices.SortStableFunc(s[0].all, fewest)
		for _, k := range s[0].all {
			s[0].byFrom[k.from] = append(s[0].byFrom[k.from], k)
			s[0].byTo[k.to] = append(s[0].byTo[k.to], k)
		}
	}
	// 兩邊輪流取對象較少的。choose 會縮短 all，所以另外留一份。
	outs, ins := v.outs.all, v.ins.all
	for o, i := 0, 0; o < len(outs) && i < len(ins); {
		k, other := outs[o], &v.ins
		if ins[i].options < k.options {
			k, other = ins[i], &v.outs
			i++
		} else {
			o++
		}
		for !k.empty() {
			partner := other.choose(k)
			if partner == nil {
				break
			}
			link(k.list[0], partner.list[0])
		}
	}
}

// choose 找出 k 可以配、而且自己的對象最少的一組。
func (s *side) choose(k *kin) (best *kin) {
	consider := func(o *kin) {
		if o != nil && !o.empty() && k.fits(o) && (best == nil || cmp.Or(cmp.Compare(o.options, best.options), cmp.Compare(o.order, best.order)) < 0) {
			best = o
		}
	}
	first := func(lists map[string][]*kin, account string) {
		list := lists[account]
		for len(list) > 0 && list[0].empty() {
			list = list[1:]
		}
		if len(lists[account]) > 0 {
			lists[account] = list
		}
		for _, o := range list { // 已經依對象多寡排序，最多跳過同一個帳戶的那幾組
			if !o.empty() && k.fits(o) {
				consider(o)
				return
			}
		}
	}
	switch {
	case k.from != "" && k.to != "":
		for _, a := range []string{k.from, ""} {
			for _, b := range []string{k.to, ""} {
				consider(s.kins[[2]string{a, b}])
			}
		}
	case k.from != "":
		first(s.byFrom, k.from)
		first(s.byFrom, "")
	case k.to != "":
		first(s.byTo, k.to)
		first(s.byTo, "")
	default:
		for len(s.all) > 0 && s.all[0].empty() {
			s.all = s.all[1:]
		}
		for _, o := range s.all {
			if !o.empty() && k.fits(o) {
				return o
			}
		}
	}
	return best
}
