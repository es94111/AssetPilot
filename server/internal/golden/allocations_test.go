package golden

import (
	"encoding/json/jsontext"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/accounts"
	"github.com/es94111/AssetPilot/server/internal/invoices"
)

func TestRepaymentAllocation(t *testing.T) {
	cases := load[struct {
		Scenario string
		Paid     jsontext.Value
		Cards    []struct {
			ID   string
			Debt jsontext.Value
		}
		Error bool
		Out   jsontext.Value
	}](t, "repayment")
	if len(cases) != 2015 {
		t.Fatalf("repayment 有 %d 筆，應有 2,000 筆加 15 筆具名案例", len(cases))
	}
	rejected := 0
	for i, c := range cases {
		cards := make([]accounts.AllocationCard, len(c.Cards))
		for j, card := range c.Cards {
			cards[j] = accounts.AllocationCard{ID: card.ID, Debt: dec(t, string(card.Debt))}
		}
		got, err := accounts.AllocateRepayment(dec(t, string(c.Paid)), cards)
		if c.Error {
			if err == nil || got != nil || len(c.Out) != 0 {
				t.Fatalf("第 %d 組 %s 應拒絕，不能回傳分配結果", i, c.Scenario)
			}
			rejected++
			continue
		}
		if err != nil {
			t.Fatalf("第 %d 組 %s 還款分配失敗：%v", i, c.Scenario, err)
		}
		checkJSON(t, i, c.Scenario, got, c.Out)
	}
	if rejected != 8 {
		t.Fatalf("應拒絕 8 筆無效還款，實際拒絕 %d 筆", rejected)
	}
}

func TestInvoiceAllocation(t *testing.T) {
	cases := load[struct {
		Scenario    string
		Items       []invoices.Item
		Paid, Total int64
		Discount    string
		Out         jsontext.Value
	}](t, "invoice-allocation")
	if len(cases) != 2012 {
		t.Fatalf("invoice-allocation 有 %d 筆，應有 2,000 筆加 12 筆具名案例", len(cases))
	}
	for i, c := range cases {
		got, err := invoices.AllocateInvoiceAmounts(c.Items, c.Paid, c.Total, c.Discount)
		if err != nil {
			t.Fatalf("第 %d 組 %s 發票分攤失敗：%v", i, c.Scenario, err)
		}
		checkJSON(t, i, c.Scenario, got, c.Out)
	}
}
