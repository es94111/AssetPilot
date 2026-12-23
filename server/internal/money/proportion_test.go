package money

import (
	"math/big"
	"testing"
)

func TestProportionalHalfUp(t *testing.T) {
	// 乘積很大時，精度 20 的中間小數會把略低於半元的結果先捨入為半元。
	const n = 9_000_000_000_000_000
	for _, tc := range []struct{ total, part, sum, want int64 }{
		{1, 1, 2, 1},
		{n - 1, n/2 + 1, n, n / 2},
		{n - 1, n / 2, n, n / 2},
		{n - 1, n/2 - 1, n, n/2 - 1},
		{n, n, n, n},
	} {
		sum := big.NewInt(tc.sum)
		got, err := ProportionalHalfUp(tc.total, tc.part, sum)
		if err != nil || got != tc.want || sum.Int64() != tc.sum {
			t.Fatalf("%+v 得到 %d, %v，分母 %s", tc, got, err, sum)
		}
	}
	for _, sum := range []*big.Int{nil, big.NewInt(0), big.NewInt(1)} {
		if _, err := ProportionalHalfUp(1, 2, sum); err == nil {
			t.Errorf("接受無效比例 2/%v", sum)
		}
	}
}
