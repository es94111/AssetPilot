package parity

import (
	"bytes"
	"reflect"
	"strings"
	"testing"

	"github.com/xuri/excelize/v2"
)

func TestCSVCells(t *testing.T) {
	raw := []byte("\ufeff日期,備註\r\n2026-01-02,\"a,b\n第二行\"\r\n")
	got, err := readSheet("csv", "text/csv; charset=utf-8", raw)
	if err != nil || got.Rows[0][0] != "日期" || got.Rows[1][1] != "a,b\n第二行" {
		t.Fatalf("read: %v %v", got, err)
	}
	for _, bad := range []string{"", "a,b\n1\n", "a\n\"bad", "a\n\xff"} {
		if _, err := readSheet("csv", "text/csv", []byte(bad)); err == nil {
			t.Error("accepted malformed csv")
		}
	}
	if _, err := readSheet("csv", "application/json", raw); err == nil {
		t.Error("accepted wrong type")
	}
}

func TestWorkbookCells(t *testing.T) {
	f := excelize.NewFile()
	t.Cleanup(func() {
		if err := f.Close(); err != nil {
			t.Error(err)
		}
	})
	if err := f.SetCellStr("Sheet1", "A1", "股數"); err != nil {
		t.Fatal(err)
	}
	if err := f.SetCellInt("Sheet1", "B2", 25); err != nil {
		t.Fatal(err)
	}
	workbook := func() []byte {
		buf, err := f.WriteToBuffer()
		if err != nil {
			t.Fatal(err)
		}
		return bytes.Clone(buf.Bytes())
	}
	got, err := readSheet("xlsx", xlsxType, workbook())
	if err != nil || got.Name != "Sheet1" || got.Rows[1][0] != "" || got.Rows[1][1] != "25" {
		t.Fatalf("read: %v %v", got, err)
	}
	if _, err := readSheet("xlsx", xlsxType, []byte("not a workbook")); err == nil {
		t.Error("accepted broken archive")
	}
	if err := f.SetCellFormula("Sheet1", "A2", "SUM(B2)"); err != nil {
		t.Fatal(err)
	}
	if _, err := readSheet("xlsx", xlsxType, workbook()); err == nil || !strings.Contains(err.Error(), "formula") {
		t.Error("unexpected formula not caught")
	}
	if _, err := f.NewSheet("Extra"); err != nil {
		t.Fatal(err)
	}
	if _, err := readSheet("xlsx", xlsxType, workbook()); err == nil || !strings.Contains(err.Error(), "sheet count") {
		t.Error("extra sheet not caught")
	}
}

func TestWorkbookNumberFormats(t *testing.T) {
	cell := func(value float64, format string, bold bool) table {
		t.Helper()
		f := excelize.NewFile()
		t.Cleanup(func() {
			if err := f.Close(); err != nil {
				t.Error(err)
			}
		})
		if err := f.SetCellValue("Sheet1", "A1", value); err != nil {
			t.Fatal(err)
		}
		style, err := f.NewStyle(&excelize.Style{CustomNumFmt: &format, Font: &excelize.Font{Bold: bold}})
		if err != nil {
			t.Fatal(err)
		}
		if err := f.SetCellStyle("Sheet1", "A1", "A1", style); err != nil {
			t.Fatal(err)
		}
		buf, err := f.WriteToBuffer()
		if err != nil {
			t.Fatal(err)
		}
		got, err := readSheet("xlsx", xlsxType, buf.Bytes())
		if err != nil {
			t.Fatal(err)
		}
		return got
	}
	date := cell(46034, "yyyy-mm-dd", false)
	if reflect.DeepEqual(date, cell(46034, "0", false)) {
		t.Error("date displayed as a serial number went unnoticed")
	}
	if !reflect.DeepEqual(date, cell(46034, "yyyy-mm-dd", true)) {
		t.Error("font change altered cell contents")
	}
	amount := cell(1.234, "0.00", false)
	if reflect.DeepEqual(amount, cell(1.234, "0.000", false)) {
		t.Error("loss of displayed precision went unnoticed")
	}
	if reflect.DeepEqual(amount, cell(1.233, "0.00", false)) {
		t.Error("loss of raw precision went unnoticed")
	}
}
