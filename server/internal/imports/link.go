package imports

import (
	"context"
	"maps"
	"slices"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/jsin"
)

type importWarning struct {
	Row    int    `json:"row"`
	Type   string `json:"type"`
	Reason string `json:"reason"`
}

// half 是還沒有連結的一筆交易，在檔案裡或已經在帳本裡。
type half struct {
	id, kind, date string
	amount         float64
	from, to       string // 帳戶與轉入帳戶。看不懂的帳戶用名稱，空白代表不知道
	note           string
	linkedID       string
}

type sameMoney struct {
	date   string
	amount float64
}

// matches 判斷轉出 o 與轉入 i 是不是同一次轉帳。兩邊都寫了帳戶就要相同，舊檔案沒有寫的不比對。
func (o *half) matches(i *half) bool {
	agree := func(a, b string) bool { return a == "" || b == "" || a == b }
	return agree(o.from, i.to) && agree(o.to, i.from)
}

func link(a, b *half) { a.linkedID, b.linkedID = b.id, a.id }

// transfers 是同一天、同金額的轉帳，依檔案的先後。
type transfers struct{ outs, ins []*half }

// pair 先連結帳戶與備註都對得上的，再來是帳戶完全對得上的，最後依先後連結沒有寫清楚帳戶的。
func (g transfers) pair() {
	if len(g.outs) == 0 || len(g.ins) == 0 {
		return
	}
	for _, note := range []func(*half) string{func(h *half) string { return h.note }, func(*half) string { return "" }} {
		exact := map[[3]string][]*half{}
		for _, i := range g.ins {
			if i.from != "" && i.to != "" && i.linkedID == "" {
				k := [3]string{i.to, i.from, note(i)}
				exact[k] = append(exact[k], i)
			}
		}
		for _, o := range g.outs {
			k := [3]string{o.from, o.to, note(o)}
			if list := exact[k]; o.linkedID == "" && len(list) > 0 {
				link(o, list[0])
				exact[k] = list[1:]
			}
		}
	}
	first := 0 // 這之前的轉入都已經連結
	for _, o := range g.outs {
		for first < len(g.ins) && g.ins[first].linkedID != "" {
			first++
		}
		for _, i := range g.ins[first:] {
			if o.linkedID == "" && i.linkedID == "" && o.matches(i) {
				link(o, i)
				break
			}
		}
	}
}

// linker 連結一次匯入的交易。old 是帳本裡被連結到的交易，要另外更新。
type linker struct {
	rows   []transactionRow
	halves []half // 和 rows 相同順序
	old    []*half

	// 讀取帳本裡這些日期還沒連結的轉帳，以及還沒有手續費的支出。
	load          func(dates []string) ([]*half, error)
	loadPurchases func(dates []string) ([]purchase, error)
}

func newLinker(ctx context.Context, q *dbq.Queries, ownerID string, rows []transactionRow) *linker {
	l := &linker{rows: rows, halves: make([]half, len(rows))}
	for i, t := range rows {
		l.halves[i] = half{id: t.id, kind: t.kind, date: t.date, amount: t.amount, from: t.accountID, to: t.toAccount, note: t.note}
		if t.accountID == "" {
			l.halves[i].from = t.accountName
		}
		if t.toAccount == "" {
			l.halves[i].to = t.toAccountName
		}
	}
	l.load = func(dates []string) (out []*half, _ error) {
		list, err := q.ImportsUnlinked(ctx, dbq.ImportsUnlinkedParams{UserID: ownerID, Dates: dates})
		for _, t := range list {
			out = append(out, &half{id: t.ID, kind: t.Type, date: t.Date, amount: t.Amount, from: t.AccountID, to: t.TransferToAccountID, note: t.Note})
		}
		return out, err
	}
	l.loadPurchases = func(dates []string) (out []purchase, _ error) {
		list, err := q.ImportsPurchases(ctx, dbq.ImportsPurchasesParams{UserID: ownerID, Dates: dates})
		for _, t := range list {
			out = append(out, purchase{&half{id: t.ID, date: t.Date, from: t.AccountID}, t.Currency, t.OriginalAmount, t.FxFee})
		}
		return out, err
	}
	return l
}

// transfers 連結轉出與轉入，配不到的列出警告。另一半已經在帳本裡時接上那一筆。
func (l *linker) transfers() ([]importWarning, error) {
	groups := map[sameMoney]*transfers{}
	var order []*transfers
	line := map[*half]int{}
	for i := range l.halves {
		h := &l.halves[i]
		if h.kind != "transfer_out" && h.kind != "transfer_in" {
			continue
		}
		k := sameMoney{h.date, h.amount}
		g := groups[k]
		if g == nil {
			g = &transfers{}
			groups[k], order = g, append(order, g)
		}
		line[h] = l.rows[i].idx + 2
		g.add(h)
	}
	dates := map[string]bool{}
	for _, g := range order {
		g.pair()
		if rest := g.rest(); len(rest) > 0 {
			dates[rest[0].date] = true
		}
	}
	if len(dates) > 0 {
		old, err := l.load(slices.Collect(maps.Keys(dates)))
		if err != nil {
			return nil, err
		}
		waiting := map[sameMoney]*transfers{}
		for _, h := range old {
			if k := (sameMoney{h.date, h.amount}); groups[k] != nil {
				if waiting[k] == nil {
					waiting[k] = &transfers{}
					for _, r := range groups[k].rest() {
						waiting[k].add(r)
					}
				}
				waiting[k].add(h)
			}
		}
		for _, g := range waiting {
			g.pairAcross(line)
		}
		for _, h := range old {
			if h.linkedID != "" {
				l.old = append(l.old, h)
			}
		}
	}
	var warnings []importWarning
	for _, g := range order {
		for _, h := range g.rest() {
			reason := "未找到對應轉入"
			if h.kind == "transfer_in" {
				reason = "未找到對應轉出"
			}
			warnings = append(warnings, importWarning{line[h], "unpaired_transfer", reason})
		}
	}
	return warnings, nil
}

func (g *transfers) add(h *half) {
	if h.kind == "transfer_out" {
		g.outs = append(g.outs, h)
	} else {
		g.ins = append(g.ins, h)
	}
}

// rest 列出還沒連結的，轉出在前。
func (g transfers) rest() (out []*half) {
	for _, list := range [][]*half{g.outs, g.ins} {
		for _, h := range list {
			if h.linkedID == "" {
				out = append(out, h)
			}
		}
	}
	return out
}

// pairAcross 只連結檔案（在 file 裡）與帳本之間的，不動帳本裡原本就沒有連結的兩筆。
func (g transfers) pairAcross(file map[*half]int) {
	split := func(list []*half) (fresh, old []*half) {
		for _, h := range list {
			if _, ok := file[h]; ok {
				fresh = append(fresh, h)
			} else {
				old = append(old, h)
			}
		}
		return fresh, old
	}
	outs, oldOuts := split(g.outs)
	ins, oldIns := split(g.ins)
	transfers{outs, oldIns}.pair()
	transfers{oldOuts, ins}.pair()
}

// accountText 是檔案裡看不懂的帳戶名稱，加上記號才不會和識別碼相同。
func accountText(v any) string {
	if name := jsin.Text(v); name != "" {
		return "?" + name
	}
	return ""
}
