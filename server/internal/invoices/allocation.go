// Package invoices 提供發票明細的金額計算。
package invoices

import (
	"errors"
	"slices"

	"github.com/cockroachdb/apd/v3"

	"github.com/es94111/AssetPilot/server/internal/money"
)

type Item struct {
	Subtotal         string `json:"subtotal"`
	AdjustedSubtotal string `json:"adjustedSubtotal"`
}

type Allocation struct {
	ItemAmounts       []int64 `json:"itemAmounts"`
	UnallocatedAmount int64   `json:"unallocatedAmount"`
}

func lineAmount(s string) (*apd.Decimal, error) {
	if s == "" {
		return apd.New(0, 0), nil
	}
	d, _, err := apd.NewFromString(s)
	if err != nil || d.Form != apd.Finite {
		return nil, errors.New("發票明細金額必須為有限數值")
	}
	return d, nil
}

// ItemsCoverTotal 只檢查明細原價扣除已知折扣後，四捨五入是否足額。
// 抵用券或額外付款影響的是分攤目標，不能拿實付金額代替發票總額。
func ItemsCoverTotal(items []Item, invoiceTotal int64, discount string) (bool, error) {
	var gross apd.Decimal
	c := apd.MakeErrDecimal(money.Invoice)
	for _, item := range items {
		v, err := lineAmount(item.Subtotal)
		if err != nil {
			return false, err
		}
		c.Add(&gross, &gross, v)
	}
	// 原始小計可留白，明確傳入的折扣不得為空。無折扣時傳 "0"。
	if discount == "" {
		return false, errors.New("折扣金額不可為空")
	}
	d, err := lineAmount(discount)
	if err != nil {
		return false, err
	}
	c.Sub(&gross, &gross, d)
	if err := c.Err(); err != nil {
		return false, err
	}
	net, err := money.RoundPlaces(&gross, 0)
	if err != nil {
		return false, err
	}
	return net.Cmp(apd.New(invoiceTotal, 0)) >= 0, nil
}

// AllocateInvoiceAmounts 對應 lib/invoiceCore.ts 的比例分攤。
// 以調整後的小計作權重，各項先向下取整，餘額按小數部分由大到小各補一元。
func AllocateInvoiceAmounts(items []Item, paid, invoiceTotal int64, discount string) (Allocation, error) {
	if paid < 0 || invoiceTotal < 0 {
		return Allocation{}, errors.New("實付金額和發票總額不得為負數")
	}
	out := Allocation{ItemAmounts: make([]int64, len(items)), UnallocatedAmount: paid}
	weights := make([]*apd.Decimal, len(items))
	var sum apd.Decimal
	c := apd.MakeErrDecimal(money.Invoice)
	for i, item := range items {
		w, err := lineAmount(item.AdjustedSubtotal)
		if err != nil {
			return Allocation{}, err
		}
		if w.Sign() < 0 {
			w = apd.New(0, 0)
		}
		weights[i] = w
		c.Add(&sum, &sum, w)
	}
	if err := c.Err(); err != nil {
		return Allocation{}, err
	}
	if paid == 0 || sum.IsZero() {
		return out, nil
	}
	covered, err := ItemsCoverTotal(items, invoiceTotal, discount)
	if err != nil {
		return Allocation{}, err
	}
	if !covered {
		return out, nil
	}

	type share struct {
		index     int
		remainder apd.Decimal
	}
	shares := make([]share, len(items))
	amount := apd.New(paid, 0)
	for i, weight := range weights {
		var exact apd.Decimal
		c.Mul(&exact, weight, amount)
		c.Quo(&exact, &exact, &sum)
		if err := c.Err(); err != nil {
			return Allocation{}, err
		}
		whole, err := money.FloorInt64(&exact)
		if err != nil {
			return Allocation{}, err
		}
		out.ItemAmounts[i] = whole
		out.UnallocatedAmount -= whole
		shares[i].index = i
		c.Sub(&shares[i].remainder, &exact, apd.New(whole, 0))
	}
	if err := c.Err(); err != nil {
		return Allocation{}, err
	}
	if out.UnallocatedAmount < 0 || out.UnallocatedAmount > int64(len(shares)) {
		return Allocation{}, errors.New("發票分攤餘額超出範圍")
	}
	// 餘數相同時維持原始明細順序，不改動呼叫端的切片。
	slices.SortStableFunc(shares, func(a, b share) int { return b.remainder.Cmp(&a.remainder) })
	for _, s := range shares[:out.UnallocatedAmount] {
		out.ItemAmounts[s.index]++
	}
	out.UnallocatedAmount = 0
	return out, nil
}
