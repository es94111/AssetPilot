package imports

import (
	"slices"
	"strings"
	"testing"
)

func TestOFXStatements(t *testing.T) {
	// 輸入順序為信用卡、銀行、銀行。Node 依類型分組，組內維持檔案順序。
	content := "<OFX>" +
		"<CCSTMTRS><CCACCTFROM><ACCTID>C</CCACCTFROM><CURDEF>USD<BANKTRANLIST>" +
		"<DTSTART>20240101<DTEND>20240430<STMTTRN><DTPOSTED>20240430<TRNAMT>5</STMTTRN></BANKTRANLIST></CCSTMTRS>" +
		"<STMTRS><BANKACCTFROM><ACCTID>B</BANKACCTFROM><CURDEF>TWD<BANKTRANLIST>" +
		"<DTSTART>20240201<DTEND>20240531<STMTTRN><DTPOSTED>20240229110000.000[+8:TST]<TRNAMT>-$1,234.5<NAME>A &amp; B</STMTTRN>" +
		"</BANKTRANLIST></STMTRS><STMTRS><BANKACCTFROM><ACCTID>B</BANKACCTFROM></STMTRS></OFX>"
	got, err := ParseOFX(content)
	if err != nil || got.Version != 1 || !slices.Equal(got.Accounts, []string{"B", "C"}) ||
		!slices.Equal(got.Kinds, []string{"bank", "credit_card"}) || got.Currency != "TWD" ||
		got.PeriodStart != "2024-01-01" || got.PeriodEnd != "2024-05-31" ||
		got.DateFrom != "2024-02-29" || got.DateTo != "2024-04-30" || len(got.Transactions) != 2 {
		t.Fatalf("帳戶或日期順序有誤：%+v, %v", got, err)
	}
	a, b := got.Transactions[0], got.Transactions[1]
	if a.Description != "A &amp; B" || a.Amount != 1234.5 || a.Direction != "debit" || b.Direction != "debit" {
		t.Fatalf("SGML 摘要或收支方向有誤：%+v", got.Transactions)
	}
}

func TestOFXEntitiesAndFallback(t *testing.T) {
	content := `<?xml version="1.0"?><OFX><STMTRS><BANKTRANLIST><!-- ignored -->
	<STMTTRN><DTPOSTED>bad</DTPOSTED><DTTRADE>20240301</DTTRADE><TRNAMT>0</TRNAMT>
	<NAME>&lt;甲&gt;  &#128512; &amp;lt;</NAME><MEMO> &quot;乙&apos; </MEMO></STMTTRN>
	</BANKTRANLIST></STMTRS></OFX>`
	got, err := ParseOFX(content)
	if err != nil || got.Version != 2 || len(got.Transactions) != 1 {
		t.Fatalf("XML：%+v，%v", got, err)
	}
	tx := got.Transactions[0]
	if tx.Description != "<甲> 😀 &lt; — \"乙'" || tx.Date != "2024-03-01" || tx.PostedDate != tx.Date || tx.Direction != "credit" {
		t.Fatalf("字元或日期處理不同：%+v", tx)
	}
}

func TestOFXInvestment(t *testing.T) {
	content := `<OFX><INVSTMTRS><INVTRANLIST>
	<BUYMF><INVTRAN><DTTRADE>20260902</DTTRADE><FITID>tx1</FITID></INVTRAN>
	<TRNAMT>10</TRNAMT><UNITS>2.5</UNITS><SECID><TICKER>ABC</TICKER></SECID></BUYMF>
	<SELLMF><DTTRADE>20260901</DTTRADE><TOTAL>-2</TOTAL></SELLMF>
	<INCOME><DTTRADE>20260903</DTTRADE><TRNAMT>-40</TRNAMT></INCOME>
	<TRANSFER/><UNKNOWN/><TRANSFER/></INVTRANLIST></INVSTMTRS></OFX>`
	got, err := ParseOFX(content)
	if err != nil || len(got.Transactions) != 3 || got.SkippedTypes["TRANSFER"] != 2 || len(got.SkippedTypes) != 1 {
		t.Fatalf("投資對帳：%+v，%v", got, err)
	}
	a, b, c := got.Transactions[0], got.Transactions[1], got.Transactions[2]
	if a.FitID != "tx1" || a.SecurityID != "ABC" || a.Units != 2.5 || a.Direction != "debit" ||
		b.Direction != "debit" || c.Direction != "credit" || got.DateFrom != "2026-09-01" {
		t.Fatalf("投資總額優先或方向有誤：%+v", got.Transactions)
	}
}

func TestOFXFieldLimits(t *testing.T) {
	edge := func(n int) string { return strings.Repeat("a", n-1) + "😀" }
	content := "<OFX><STMTRS><BANKTRANLIST><STMTTRN><DTPOSTED>20240101<TRNAMT>2<TRNTYPE>" + edge(32) + "<FITID>" + edge(128) + "<NAME>" + edge(500) + "</STMTTRN></BANKTRANLIST></STMTRS></OFX>"
	got, err := ParseOFX(content)
	if err != nil || len(got.Transactions) != 1 {
		t.Fatalf("欄位邊界：%+v，%v", got, err)
	}
	tx := got.Transactions[0]
	if tx.FitID != strings.Repeat("a", 127) || tx.TypeCode != strings.Repeat("a", 31) || tx.Description != strings.Repeat("a", 499) {
		t.Fatal("欄位截斷錯誤")
	}
}

func TestOFXNumericEntities(t *testing.T) {
	// Node 的 String.fromCodePoint 可以把相鄰的高低代理碼組成一個字元。
	parse := func(value string) (OFXResult, error) {
		return ParseOFX("<?xml?><OFX><STMTRS><CURDEF>" + value + "</CURDEF></STMTRS></OFX>")
	}
	for _, pair := range []string{"&#128512;", "&#55357;&#56832;"} {
		got, err := parse("a" + pair + "&#38;amp;b")
		if err != nil || got.Currency != "a😀&b" {
			t.Errorf("字元 %q 得到 %q，%v", pair, got.Currency, err)
		}
	}
	for input, want := range map[string]string{
		"&#1114112;&#1114113;":                "Invalid code point 1114112",
		"&#" + strings.Repeat("1", 360) + ";": "Invalid code point Infinity",
	} {
		if _, err := parse(input); err == nil || err.Error() != want {
			t.Errorf("錯誤應為 %q，得到 %v", want, err)
		}
	}
	prefix := strings.Repeat("a", 4095)
	got, err := parse(prefix + "😀<!-- ignored -->b")
	if err != nil || got.Currency != prefix+"b" {
		t.Error("跨註解的文字未依 UTF-16 長度保留整個字元")
	}
}
