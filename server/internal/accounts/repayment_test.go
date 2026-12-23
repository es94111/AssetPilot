package accounts

import (
	"slices"
	"strconv"
	"testing"

	"github.com/cockroachdb/apd/v3"
)

func TestRepaymentInputOrder(t *testing.T) {
	one := apd.New(1, 0)
	cards := []AllocationCard{{"z", one}, {"b", one}, {"a", one}}
	got, err := AllocateRepayment(apd.New(7, 0), cards)
	want := []Repayment{{"z", 3}, {"b", 2}, {"a", 2}}
	if err != nil || !slices.Equal(got, want) {
		t.Fatalf("欠款相同時應由第一張卡吸收餘額，得到 %+v, %v", got, err)
	}
}

func TestRepaymentLargeDebtSum(t *testing.T) {
	// 個別金額都在 JS 安全整數內，但加總及相乘都會超出 int64。
	const payment = 9_007_199_254_740_991
	cards := make([]AllocationCard, 1025)
	for i := range cards {
		cards[i] = AllocationCard{ID: strconv.Itoa(i), Debt: apd.New(payment, 0)}
	}
	got, err := AllocateRepayment(apd.New(payment, 0), cards)
	if err != nil || len(got) != len(cards) {
		t.Fatalf("分配 %d 張卡：%v", len(got), err)
	}
	var sum int64
	for i, r := range got {
		want := int64(8_787_511_468_040)
		if i == 0 {
			want = 8_787_511_468_031
		}
		if r.CardID != strconv.Itoa(i) || r.Amount != want {
			t.Fatalf("第 %d 張卡得到 %+v，應分到 %d", i, r, want)
		}
		sum += r.Amount
	}
	if sum != payment {
		t.Fatalf("還款金額不守恆：%d", sum)
	}
}
