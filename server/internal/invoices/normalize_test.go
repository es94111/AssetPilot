package invoices

import (
	"encoding/json"
	"encoding/json/jsontext"
	jsonv2 "encoding/json/v2"
	"errors"
	"reflect"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/golden"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
)

func TestProviderPages(t *testing.T) {
	type page struct {
		Invoices   []providerInvoice
		RawCount   int
		TotalPages int
		TotalCount int
	}
	failed := 0
	for i, c := range golden.Load[struct {
		Root  jsontext.Value
		Page  int
		Error string
		Out   *page
	}](t, "invoice-provider") {
		var root any
		if len(c.Root) > 0 {
			if err := json.Unmarshal(c.Root, &root); err != nil {
				t.Fatal(err)
			}
		}
		got, err := normalizePage(root, c.Page)
		if c.Error != "" {
			var reject *httpapi.RejectError
			if !errors.As(err, &reject) || !strings.Contains(string(reject.Response.Body), c.Error) {
				t.Errorf("第 %d 筆應拒絕：%s\n得到 %+v %v", i, short(c.Root), got, err)
				failed++
			}
		} else if err != nil {
			t.Errorf("第 %d 筆 %s\n應為 %+v，得到錯誤 %v", i, short(c.Root), *c.Out, err)
			failed++
		} else {
			mine := page{got.invoices, got.raw, got.pages, got.totalCount}
			a, _ := jsonv2.Marshal(mine)
			b, _ := jsonv2.Marshal(*c.Out)
			if !reflect.DeepEqual(a, b) {
				t.Errorf("第 %d 筆 %s\n應為 %s\n得到 %s", i, short(c.Root), short(b), short(a))
				failed++
			}
		}
		if failed > 15 {
			t.Fatal("差異太多，先停止")
		}
	}
}

func short(b []byte) string {
	if len(b) > 700 {
		return string(b[:700]) + "…"
	}
	return string(b)
}
