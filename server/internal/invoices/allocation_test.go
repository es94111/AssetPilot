package invoices

import (
	"slices"
	"testing"
)

func TestInvoicePrecision(t *testing.T) {
	items := []Item{{"1", "1"}, {"1", "1.00000000000000000000000000000001"}}
	got, err := AllocateInvoiceAmounts(items, 1, 2, "0")
	if err != nil || !slices.Equal(got.ItemAmounts, []int64{0, 1}) || got.UnallocatedAmount != 0 {
		t.Fatalf("第 32 位小數較大的第二項應分到 1 元，得到 %+v, %v", got, err)
	}
}

func TestInvoiceInvalidAmounts(t *testing.T) {
	for _, tc := range []struct {
		line     Item
		discount string
	}{
		{Item{"bad", "1"}, "0"},
		{Item{"1", "1"}, ""},
		{Item{"1", "bad"}, "0"},
		{Item{"1", "NaN"}, "0"},
		{Item{"1", "1"}, "Infinity"},
	} {
		if _, err := AllocateInvoiceAmounts([]Item{tc.line}, 1, 1, tc.discount); err == nil {
			t.Errorf("接受無效金額 %+v", tc)
		}
	}
}
