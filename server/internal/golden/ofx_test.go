package golden

import (
	"encoding/json/jsontext"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/imports"
)

func TestOFX(t *testing.T) {
	cases := load[struct {
		Scenario, Content, Encoding string
		Bytes                       []byte
		Out                         jsontext.Value
		Error                       string
	}](t, "ofx")
	if len(cases) != 2012 {
		t.Fatalf("ofx 有 %d 筆，應有 2,000 筆加 12 筆具名案例", len(cases))
	}
	rejected, transactions := 0, 0
	for i, c := range cases {
		content := c.Content
		if c.Encoding != "" || c.Bytes != nil || c.Scenario == "bank-big5" {
			decoded, err := decodeStatement(c.Encoding, c.Bytes)
			if err != nil || decoded != content {
				t.Fatalf("第 %d 組 %s 對帳檔解碼與 Node 不符：%v", i, c.Scenario, err)
			}
			content = decoded
		}
		got, err := imports.ParseOFX(content)
		if c.Error != "" {
			if err == nil || err.Error() != c.Error || len(c.Out) != 0 || len(got.Transactions) != 0 {
				t.Fatalf("第 %d 組 %s 得到 %v，應為 %s", i, c.Scenario, err, c.Error)
			}
			rejected++
			continue
		}
		if err != nil {
			t.Fatalf("第 %d 組 %s 解析失敗：%v", i, c.Scenario, err)
		}
		transactions += len(got.Transactions)
		checkJSON(t, i, c.Scenario, got, c.Out)
	}
	if rejected != 158 || transactions != 20941 {
		t.Fatalf("預期 158 份拒絕、20,941 筆交易，得到 %d、%d", rejected, transactions)
	}
}
