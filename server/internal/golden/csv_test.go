package golden

import (
	"encoding/json/jsontext"
	"errors"
	"strings"
	"testing"
	"unicode/utf8"

	"golang.org/x/text/encoding/traditionalchinese"

	"github.com/es94111/AssetPilot/server/internal/imports"
)

// 對帳 API 接收已解碼的文字。測試從檔案位元組開始，保留 BOM 給解析器移除。
func decodeStatement(encoding string, b []byte) (string, error) {
	switch encoding {
	case "utf-8":
		if utf8.Valid(b) {
			return string(b), nil
		}
	case "big5":
		s, err := traditionalchinese.Big5.NewDecoder().String(string(b))
		if err == nil && !strings.ContainsRune(s, utf8.RuneError) {
			return s, nil
		}
	}
	return "", errors.New("無法依指定編碼解碼對帳檔")
}

func TestStatementDecoding(t *testing.T) {
	for name, b := range map[string][]byte{"utf-8": {0xff}, "big5": {0xa4}, "unknown": {'a'}} {
		if _, err := decodeStatement(name, b); err == nil {
			t.Fatalf("接受無效的 %s 資料", name)
		}
	}
}

func TestReconciliationCSV(t *testing.T) {
	cases := load[struct {
		Scenario, Encoding string
		Bytes              []byte
		Profile            imports.CSVProfile
		Out                jsontext.Value
		Error              string
	}](t, "csv")
	if len(cases) != 2013 {
		t.Fatalf("csv 有 %d 筆，應有 2,000 筆加 13 筆具名案例", len(cases))
	}
	rejected := 0
	for i, c := range cases {
		text, err := decodeStatement(c.Encoding, c.Bytes)
		if err != nil {
			t.Fatalf("第 %d 組 %s：%v", i, c.Scenario, err)
		}
		got, err := imports.ParseReconciliationCSV(text, c.Profile)
		if c.Error != "" {
			if err == nil || err.Error() != c.Error || len(c.Out) != 0 || len(got.Rows) != 0 {
				t.Fatalf("第 %d 組 %s 得到 %v，應為 %s", i, c.Scenario, err, c.Error)
			}
			rejected++
			continue
		}
		if err != nil {
			t.Fatalf("第 %d 組 %s：%v", i, c.Scenario, err)
		}
		checkJSON(t, i, c.Scenario, got, c.Out)
	}
	if rejected != 8 {
		t.Fatalf("應拒絕 8 份 CSV，實際拒絕 %d 份", rejected)
	}
}
