package imports

import (
	"cmp"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

// 匯入交易時，每一列都要決定三件事：帳本裡是不是已經有、和哪一筆是同一次轉帳、手續費屬於哪一筆消費。
// 三件事互相影響，所以一起做（見 matcher.run）。成對的兩筆一定要一起判斷，只寫入一半帳戶餘額就會錯。

// half 是一筆交易，在檔案裡或已經在帳本裡。
type half struct {
	id, kind, date string
	amount         float64 // 台幣
	currency       string  // 大寫
	original       float64 // 原幣金額
	fee            float64 // 匯兌手續費，沒有寫是 0
	category       string
	from, to       string // 帳戶與轉入帳戶。看不懂的帳戶用名稱，見 accountText。空白代表不知道
	note           string

	contents []string // 比對重複用的內容，見 contentKey。檔案的列可能有好幾種寫法
	money    string   // 比對重複用的幣別。空白代表檔案沒有寫
	detail   string   // 轉入帳戶，或手續費的原交易。空白代表不知道
	isFee    bool     // 手續費

	anyPurchase bool // 檔案的手續費只寫了「是」

	done     bool   // 檔案的列：帳本裡已經有，不寫入。帳本的交易：已經對到檔案的某一列
	twin     *half  // 檔案的列對到帳本的哪一筆
	partner  *half  // 帳本裡原本就連結的另一筆
	linkedID string // 連結的另一筆
	changed  bool   // 帳本的交易這次才連結，要更新
}

// contentKey 是比對重複用的內容。不看備註前後的空白與換行的寫法，網頁讀取檔案時會去掉。
func contentKey(date, kind, categoryID string, amount float64, accountID, note string) string {
	if strings.ContainsRune(note, '\r') {
		note = strings.ReplaceAll(strings.ReplaceAll(note, "\r\n", "\n"), "\r", "\n")
	}
	if kind == "transfer_out" || kind == "transfer_in" {
		categoryID = "" // 匯入不看轉帳的分類，帳本裡卻可能有（清單全選再批次改分類）
	}
	return audit.TxHash(date, kind, categoryID, amount, accountID, jsin.Trim(note))
}

func (h *half) transfer() bool { return h.kind == "transfer_out" || h.kind == "transfer_in" }
func (h *half) foreign() bool  { return h.currency != "TWD" }

// free 代表還沒有對到，也還沒有連結。
func (h *half) free() bool { return !h.done && h.linkedID == "" }

func link(a, b *half) {
	a.linkedID, b.linkedID = b.id, a.id
	a.changed, b.changed = true, true
}

// anything 是 pool 的萬用欄位。
const anything = "\x00"

type poolKey struct{ content, money, detail string }

// pool 依內容找出還沒有對到的交易。內容相同的可以有好幾筆，每一筆只能用一次。
type pool map[poolKey][]*half

func newPool(list []*half) pool {
	p := make(pool, len(list))
	for _, h := range list {
		for _, content := range h.contents {
			for _, money := range []string{h.money, anything} {
				for _, detail := range []string{h.detail, anything} {
					k := poolKey{content, money, detail}
					p[k] = append(p[k], h)
				}
			}
		}
	}
	return p
}

// find 找出內容相同的一筆。兩邊都有寫的幣別與細節（轉入帳戶、手續費的原交易）要相同，
// 有一邊不知道時才不比對。優先選寫法完全相同的。
func (p pool) find(h *half) *half {
	details := []string{h.detail, ""}
	if h.detail == "" {
		details[1] = anything
	}
	return p.pick(h, details)
}

// findPlain 只找不知道細節的，例如舊版匯入後變成一般支出的手續費。
func (p pool) findPlain(h *half) *half { return p.pick(h, []string{""}) }

func (p pool) pick(h *half, details []string) *half {
	monies := []string{h.money, ""}
	if h.money == "" {
		monies = []string{anything}
	}
	for _, content := range h.contents {
		for _, detail := range details {
			for _, money := range monies {
				k := poolKey{content, money, detail}
				list := p[k]
				for len(list) > 0 && list[0].done {
					list = list[1:]
				}
				if len(p[k]) > 0 {
					p[k] = list
				}
				if len(list) > 0 {
					return list[0]
				}
			}
		}
	}
	return nil
}

// matcher 比對一次匯入的檔案與帳本裡同一天的交易。
type matcher struct{ file, ledger []*half }

// same 記下檔案的列 row 就是帳本的 old。
func same(row, old *half) { row.done, old.done, row.twin = true, true, old }

func (m matcher) run() {
	all, rows := newPool(m.ledger), newPool(nil)
	if len(m.ledger) > 0 {
		rows = newPool(m.file)
	}
	// 一、帳本裡成對的（轉帳的兩筆、消費與手續費），檔案裡兩筆都有才算已經匯入過。
	for _, a := range m.ledger {
		if b := a.partner; b != nil && (a.kind == "transfer_out" || a.isFee) && !a.done && !b.done {
			if x, y := rows.find(a), rows.find(b); x != nil && y != nil {
				same(x, a)
				same(y, b)
			}
		}
	}
	// 二、一般的收入與支出，檔案裡的次數扣掉帳本已經有的次數。
	for _, h := range m.file {
		if !h.done && !h.transfer() && !h.isFee {
			if old := all.find(h); old != nil {
				same(h, old)
			}
		}
	}
	m.transfers(all)
	m.fees(all)
}

func (m matcher) transfers(all pool) {
	// 三、檔案裡的轉出與轉入先配成一組。帳本裡沒有連結的那一半可能就是其中一筆，兩筆都不是才整組寫入。
	outs, ins := waiting(m.file)
	pairTransfers(outs, ins)
	var lone []*half
	for _, h := range m.ledger {
		if h.transfer() && h.free() && h.partner == nil {
			lone = append(lone, h)
		}
	}
	unlinked := newPool(lone)
	byID := make(map[string]*half, len(ins))
	for _, i := range ins {
		byID[i.id] = i
	}
	for _, o := range outs {
		i := byID[o.linkedID]
		if i == nil {
			continue
		}
		oldOut, oldIn := unlinked.find(o), unlinked.find(i)
		switch {
		case oldOut != nil && oldIn != nil:
			same(o, oldOut)
			same(i, oldIn)
			link(oldOut, oldIn) // 帳本裡兩筆都有，只是沒有連結。不接上的話，之後刪除一筆會留下另一筆
		case oldOut != nil:
			same(o, oldOut)
			link(oldOut, i)
		case oldIn != nil:
			same(i, oldIn)
			link(o, oldIn)
		}
	}
	// 四、檔案裡只有一半的：帳本裡已經有就略過，否則接上帳本裡還沒連結的另一半。
	outs, ins = waiting(m.file)
	for _, h := range append(outs, ins...) {
		if old := all.find(h); old != nil {
			same(h, old)
		}
	}
	outs, ins = waiting(m.file)
	oldOuts, oldIns := waiting(lone)
	pairTransfers(outs, oldIns)
	pairTransfers(oldOuts, ins)
}

// waiting 列出還沒有對到、也還沒有連結的轉出與轉入。
func waiting(list []*half) (outs, ins []*half) {
	for _, h := range list {
		switch {
		case !h.free():
		case h.kind == "transfer_out":
			outs = append(outs, h)
		case h.kind == "transfer_in":
			ins = append(ins, h)
		}
	}
	return outs, ins
}

// fees 把手續費接回原交易。接不上的當成一般支出。
func (m matcher) fees(all pool) {
	var fees, bought, old []*half
	for _, h := range m.file {
		if h.isFee && !h.done {
			// 舊版匯入的手續費是一般支出，看不出原交易，內容相同就當成已經有了。
			if plain := all.findPlain(h); plain != nil {
				same(h, plain)
			} else {
				fees = append(fees, h)
			}
		}
	}
	if len(fees) == 0 {
		return
	}
	buys := func(h *half) bool { return h.kind == "expense" && !h.isFee && h.linkedID == "" && h.partner == nil }
	for _, h := range m.file { // 原交易在同一份檔案裡，可能是新的，也可能帳本已經有、只差手續費
		h = cmp.Or(h.twin, h)
		if buys(h) {
			bought = append(bought, h)
		}
	}
	for _, h := range m.ledger {
		if buys(h) {
			old = append(old, h)
		}
	}
	// 手續費的分類和原交易相同，所以檔案與帳本都先找分類相同的，再放寬。
	fees = attachFees(fees, bought, true)
	rest := fees[:0]
	for _, h := range fees {
		if twin := all.find(h); twin != nil {
			same(h, twin)
		} else {
			rest = append(rest, h)
		}
	}
	rest = attachFees(rest, old, true)
	rest = attachFees(rest, bought, false)
	for _, h := range attachFees(rest, old, false) {
		h.isFee = false
	}
}

// accountText 是檔案裡找不到的帳戶名稱，加上記號才不會和識別碼相同。
func accountText(name string) string {
	if name == "" {
		return ""
	}
	return "?" + name
}

// currencyOf 把幣別統一成大寫，沒有寫是台幣。
func currencyOf(s string) string { return cmp.Or(textx.Upper(jsin.Trim(s)), "TWD") }
