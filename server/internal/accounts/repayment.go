package accounts

import (
	"cmp"
	"errors"
	"math/big"
	"slices"

	"github.com/cockroachdb/apd/v3"

	"github.com/es94111/AssetPilot/server/internal/money"
)

type AllocationCard struct {
	ID   string
	Debt *apd.Decimal
}

type Repayment struct {
	CardID string `json:"cardId"`
	Amount int64  `json:"amount"`
}

func positiveInteger(d *apd.Decimal) (int64, bool) {
	if d == nil || d.Form != apd.Finite || d.Sign() <= 0 {
		return 0, false
	}
	n, err := d.Int64()
	return n, err == nil
}

// AllocateRepayment 對應 lib/creditCardRepaymentAllocation.ts。呼叫端先按
// 建立時間及 ID 排好卡片。保留這個順序，讓同額欠款的第一張卡吸收取整差額。
func AllocateRepayment(paid *apd.Decimal, cards []AllocationCard) ([]Repayment, error) {
	if len(cards) == 0 {
		return nil, errors.New("cards 至少需 1 張")
	}
	total, ok := positiveInteger(paid)
	if !ok {
		return nil, errors.New("totalAmount 必須為正整數")
	}
	if total < int64(len(cards)) {
		return nil, errors.New("totalAmount 不得小於卡片張數")
	}
	debts := make([]int64, len(cards))
	var sum big.Int
	anchor := 0
	for i, card := range cards {
		debt, ok := positiveInteger(card.Debt)
		if !ok {
			return nil, errors.New("每張卡 debt 必須為正整數")
		}
		debts[i] = debt
		sum.Add(&sum, big.NewInt(debt))
		if debt > debts[anchor] {
			anchor = i
		}
	}

	out := make([]Repayment, len(cards))
	remaining := total
	for i, card := range cards {
		amount, err := money.ProportionalHalfUp(total, debts[i], &sum)
		if err != nil {
			return nil, err
		}
		out[i] = Repayment{CardID: card.ID, Amount: amount}
		remaining -= amount
	}
	out[anchor].Amount += remaining

	// 每張卡至少還 1 元。只需追回補足保底所增加的金額。
	var excess int64
	for i, r := range out {
		if r.Amount < 1 {
			excess += 1 - r.Amount
			out[i].Amount = 1
		}
	}
	if excess > 0 {
		// 以補足後的金額排序一次，扣減途中不再改變先後。
		order := make([]int, len(cards))
		for i := range order {
			order[i] = i
		}
		slices.SortStableFunc(order, func(i, j int) int {
			return cmp.Compare(out[j].Amount, out[i].Amount)
		})
		for _, i := range order {
			take := min(excess, out[i].Amount-1)
			out[i].Amount -= take
			excess -= take
			if excess == 0 {
				break
			}
		}
	}
	for _, r := range out {
		if r.Amount < 1 || r.Amount > total {
			return nil, errors.New("還款分配超出範圍")
		}
		total -= r.Amount
	}
	if total != 0 {
		return nil, errors.New("還款分配總額不符")
	}
	return out, nil
}
