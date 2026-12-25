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

// 沒有標題列時用 #1、#2 指定第幾欄。其他寫法、超出範圍的欄都當成沒有，和以前一樣每一列都讀不出來。
func TestCSVWithoutHeader(t *testing.T) {
	const text = "2026-02-01,早餐,-65\n2026-02-02,午餐,120"
	parse := func(columns string) CSVResult {
		got, err := ParseReconciliationCSV(text, CSVProfile{HasHeader: new(false), Columns: jsontext.Value(columns)})
		if err != nil {
			t.Fatal(err)
		}
		return got
	}
	got := parse(`{"date":"#1","amount":"#3","description":"#2"}`)
	if len(got.Rows) != 2 || len(got.Errors)+len(got.MissingColumns) != 0 || got.Rows[0].Line != 1 || got.Rows[0].Description != "早餐" ||
		got.Rows[0].Direction != "debit" || got.Rows[1].Amount != 120 || got.Rows[1].Direction != "credit" {
		t.Errorf("沒有標題列：%+v", got)
	}
	for _, name := range []string{"#0", "#-1", "#", "1", "金額", "#4", "#99999999999999999999"} {
		if got := parse(`{"date":"#1","amount":"` + name + `"}`); len(got.Rows) != 0 || len(got.Errors) != 2 {
			t.Errorf("金額欄 %q 不該讀得出來：%+v", name, got)
		}
	}
	// 有標題列時，叫做 #1 的欄還是照名字找。
	named, err := ParseReconciliationCSV("金額,#1\n5,2026-02-01", CSVProfile{Columns: jsontext.Value(`{"date":"#1","amount":"金額"}`)})
	if err != nil || len(named.Rows) != 1 || named.Rows[0].Amount != 5 {
		t.Errorf("標題叫做 #1：%+v %v", named, err)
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

// 備註裡的引號不能讓後面幾列消失。每一列不是讀出來，就是說得出第幾列有問題。
func TestCSVQuotesNeverSwallowRows(t *testing.T) {
	p := CSVProfile{Columns: jsontext.Value(`{"date":"日","amount":"額","description":"摘要"}`)}
	const after = "\n2026/1/3,-60,早餐\n2026/1/4,-70,午餐"
	for _, tc := range []struct {
		name, text string
		rows       int
		first      string
		errors     []int
	}{
		{"引號在中間", "日,額,摘要\n2026/1/2,-5000,24\" 螢幕" + after, 3, "24\" 螢幕", nil},
		{"引號在最後", "日,額,摘要\n2026/1/2,-5000,螢幕 24\"" + after, 3, "螢幕 24\"", nil},
		{"一格裡換行", "日,額,摘要\n2026/1/2,-5000,\"上\n下\"" + after, 3, "上\n下", nil},
		{"沒有關起來", "日,額,摘要\n2026/1/2,-5000,好\n2026/1/2,-1,\"24 吋" + after, 1, "好", []int{3}},
		{"關到別列的引號", "日,額,摘要\n2026/1/2,-1,\"24 吋\n2026/1/3,-60,\"30 吋\n2026/1/4,-70,午餐", 1, "午餐", []int{2}},
		{"內容裡的逗號沒有加引號", "日,額,摘要\n2026/1/2,-1,全聯,內湖" + after, 2, "早餐", []int{2}},
		{"標題少寫一欄", "日,額,摘要\n2026/1/2,-1,全聯,A1\n2026/1/3,-2,早餐,A2", 2, "全聯", nil},
		{"最後多了逗號", "日,額,摘要\n2026/1/2,-1,全聯,,\n2026/1/3,-2,早餐", 2, "全聯", nil},
	} {
		got, err := ParseReconciliationCSV(tc.text, p)
		lines := []int(nil)
		for _, e := range got.Errors {
			lines = append(lines, e.Line)
		}
		if err != nil || len(got.Rows) != tc.rows || got.Rows[0].Description != tc.first || !slices.Equal(lines, tc.errors) {
			t.Errorf("%s：%+v, %v", tc.name, got, err)
		}
	}
	if _, err := ParseReconciliationCSV("日,額,\"摘要\n2026/1/2,-1,全聯", p); err == nil || !strings.HasPrefix(err.Error(), "第 1 列的引號沒有關起來") {
		t.Errorf("標題的引號沒有關：%v", err)
	}
}
