package imports

import (
	"encoding/json/jsontext"
	"slices"
	"strings"
	"testing"
)

func TestCSVQuotedRows(t *testing.T) {
	profile := CSVProfile{Columns: jsontext.Value(`{"date":"日","amount":"額","description":"摘要","fitid":"識別碼","account":"帳號"}`)}
	text := "\ufeff日,額,摘要,識別碼,帳號\r\n\r\n2024年2月29日, \"-$1,250.25\",\"換行\r\nA\"\"B\",id,@銀行\r"
	got, err := ParseReconciliationCSV(text, profile)
	if err != nil || len(got.Rows) != 1 || len(got.Errors) != 0 {
		t.Fatalf("CSV：%+v, %v", got, err)
	}
	row := got.Rows[0]
	if row.Date != "2024-02-29" || row.Line != 2 || row.Amount != 1250.25 || row.Direction != "debit" ||
		row.Description != "換行\nA\"B" || row.FitID != "id" || row.Account != "銀行" {
		t.Fatalf("錯誤解析 %+v", row)
	}
}

func TestCSVDerivedID(t *testing.T) {
	profile := CSVProfile{Columns: jsontext.Value(`{"date":"日","amount":"額","description":"摘要"}`)}
	got, err := ParseReconciliationCSV("日,額,摘要\n2026/2/1,0.125,遇到半分\n2026/3/4,1.005,小數", profile)
	if err != nil || len(got.Rows) != 2 || got.Rows[0].FitID != "csv|2026-02-01|credit|0.13|遇到半分" ||
		got.Rows[1].FitID != "csv|2026-03-04|credit|1.00|小數" {
		t.Fatalf("交易識別碼與 Number.toFixed(2) 不符：%+v, %v", got, err)
	}
}

func TestCSVDateFormats(t *testing.T) {
	for _, tc := range []struct{ input, format, want string }{
		{"02/03/2024", "auto", "2024-02-03"}, {"02/03/2024", "DD/MM/YYYY", "2024-03-02"},
		{"29/02/2024", "auto", "2024-02-29"}, {"29-2-2024", "auto", "2024-02-29"},
		{"20240229", "auto", "2024-02-29"}, {"20260229", "auto", ""},
		{"0099-01-01", "auto", ""}, {"2026-3-4", "YYYY/MM/DD", ""},
	} {
		if got := csvDate(tc.input, tc.format); got != tc.want {
			t.Errorf("%+v 得到 %q", tc, got)
		}
	}
}

func TestCSVColumnsAndNoHeader(t *testing.T) {
	p := CSVProfile{Columns: jsontext.Value(`{"description":"摘要","amount":"額","date":"日"}`)}
	if _, err := ParseReconciliationCSV("日\n2024/1/1", p); err == nil || err.Error() != "CSV 缺少對應欄位：摘要、額（實際標題：日）" {
		t.Fatalf("欄位順序不符：%v", err)
	}
	p.HasHeader = new(false)
	got, err := ParseReconciliationCSV("2024/1/1,1", p)
	if err != nil || !slices.Equal(got.MissingColumns, []string{"摘要", "額", "日"}) ||
		len(got.Errors) != 1 || got.Errors[0].Line != 1 {
		t.Fatalf("無標題列：%+v, %v", got, err)
	}
}

func TestCSVNeutralize(t *testing.T) {
	for input, want := range map[string]string{
		"'=1+1": "=1+1", "\t=1+1": "1+1", "@SUM(A1)": "SUM(A1)", "+A1": "A1",
		"-1,234": "-1,234", "-€0.25": "-€0.25", "'-2": "-2", "-.5": "-.5",
	} {
		if got := neutralizeCSV(input); got != want {
			t.Errorf("%q 得到 %q，應為 %q", input, got, want)
		}
	}
}

func TestCSVCreditCard(t *testing.T) {
	p := CSVProfile{AmountSign: "credit_card", Columns: jsontext.Value(`{"date":"日","debit":"借","credit":"貸"}`)}
	got, err := ParseReconciliationCSV("日,借,貸\n20240229,12,15\n20240229,,(2.75)\n20240229,0,0", p)
	if err != nil || len(got.Rows) != 2 || len(got.Errors) != 1 || got.Errors[0].Line != 4 ||
		got.Rows[0].Direction != "credit" || got.Rows[0].Amount != 12 ||
		got.Rows[1].Direction != "debit" || got.Rows[1].Amount != 2.75 {
		t.Fatalf("信用卡借貸分欄：%+v, %v", got, err)
	}
}

func TestCSVLengthLimits(t *testing.T) {
	p := CSVProfile{Columns: jsontext.Value(`{"date":"日","amount":"額","description":"文","account":"戶","fitid":"碼"}`)}
	s := strings.Repeat("😀", 256)
	got, err := ParseReconciliationCSV("日,額,文,戶,碼\n2024/1/1,1,"+s+","+s+","+s, p)
	if err != nil || len(got.Rows) != 1 || got.Rows[0].Description != s[:1000] || got.Rows[0].Account != s[:128] || got.Rows[0].FitID != s[:256] {
		t.Fatal("摘要、帳戶或識別碼長度不符合 UTF-16 單位數")
	}
}
