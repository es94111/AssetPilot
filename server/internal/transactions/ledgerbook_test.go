package transactions_test

import (
	"fmt"
	"math/rand/v2"
	"slices"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// item 是一筆交易應有的內容，由測試自己維護，不讀正式程式的結果。金額用整數，避免浮點數誤差。
type item struct {
	kind, currency, date, category, account string
	twd, original                           int64 // 台幣是元，原幣是分
	excluded, fee                           bool
	linked                                  string
}

func (v *item) transfer() bool { return strings.HasPrefix(v.kind, "transfer") }

const usdRate = 3250 // 1 USD = 32.50 元

// half 四捨五入，半數進位。金額都是正數。
func half(n, d int64) int64 { return (2*n + d) / (2 * d) }

type book struct {
	e     env
	r     *rand.Rand
	items map[string]*item
	log   []string
}

func (b *book) pick(list ...string) string { return list[b.r.IntN(len(list))] }

// date 集中在月底前後，讓修改常常跨月。
func (b *book) date() string {
	return b.pick("2026-01-30", "2026-01-31", "2026-02-01", "2026-02-02", "2026-02-28", "2026-03-01")
}

// ids 隨機選出幾筆，不選手續費（只選手續費會被拒絕，見 TestBatchCannotSplitFee）。
func (b *book) ids(n int, ok func(*item) bool) []string {
	var all []string
	for id, v := range b.items {
		if !v.fee && ok(v) {
			all = append(all, id)
		}
	}
	slices.Sort(all)
	b.r.Shuffle(len(all), func(i, j int) { all[i], all[j] = all[j], all[i] })
	return all[:min(n, len(all))]
}

// form 隨機產生收支的內容，回傳請求、應有的結果與手續費。
func (b *book) form() (string, item, int64) {
	v := item{
		kind: b.pick("expense", "expense", "income"), currency: b.pick("TWD", "USD"), date: b.date(),
		account: b.pick("bank", "cash", "usd", "card"), excluded: b.r.IntN(5) == 0, original: int64(100 + b.r.IntN(50000)),
	}
	v.category = map[string]string{"expense": b.pick("lunch", "dinner"), "income": "salary"}[v.kind]
	if v.currency == "TWD" && b.r.IntN(2) == 0 { // 常常和發票金額相同
		v.original = int64(1+b.r.IntN(40)) * 1000
	}
	v.twd = half(v.original, 100)
	if v.currency == "USD" {
		v.twd = half(v.original*usdRate, 10000)
	}
	var fee int64
	if v.currency == "USD" && v.account == "card" { // 收入的手續費只計算、不寫入
		fee = half(v.twd*15, 1000)
	}
	if v.kind == "income" {
		fee = 0
	}
	body := fmt.Sprintf(`{"type":%q,"amount":%d.%02d,"currency":%q,"date":%q,"accountId":%q,"categoryId":%q,"excludeFromStats":%t,"note":"n"}`,
		v.kind, v.original/100, v.original%100, v.currency, v.date, v.account, v.category, v.excluded)
	return body, v, fee
}

// setFee 讓手續費跟著原交易新增、修改或刪除。
func (b *book) setFee(id string, fee int64) {
	v := b.items[id]
	delete(b.items, v.linked)
	v.linked = ""
	if fee > 0 { // 編號由伺服器決定，只從資料庫借來當鍵值
		v.linked = testdb.One[string](b.e.t, b.e.s, "SELECT COALESCE(linked_id, '') FROM transactions WHERE id = $1", id)
		b.items[v.linked] = &item{"expense", "TWD", v.date, v.category, v.account, fee, fee * 100, v.excluded, true, id}
	}
}

func (b *book) remove(ids []string) {
	for _, id := range ids {
		if v := b.items[id]; v != nil {
			delete(b.items, v.linked)
			delete(b.items, id)
		}
	}
}
