package export

import (
	"archive/zip"
	"bufio"
	"encoding/xml"
	"fmt"
	"io"
	"slices"
	"strconv"
	"strings"
)

// Excel 檔是幾個 XML 檔壓成的 ZIP，這裡直接寫出，不用 excelize。
// excelize 會把數字縮成 15 位有效數字，日期時間的序列值就和 Node 不同。
const (
	xmlHead       = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>` + "\n"
	mainNamespace = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
	relationships = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
	packageRels   = "http://schemas.openxmlformats.org/package/2006/relationships"
	contentTypes  = "application/vnd.openxmlformats-officedocument.spreadsheetml."
)

var fixedParts = [][2]string{
	{"[Content_Types].xml", `<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">` +
		`<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/>` +
		`<Override PartName="/xl/workbook.xml" ContentType="` + contentTypes + `sheet.main+xml"/>` +
		`<Override PartName="/xl/worksheets/sheet1.xml" ContentType="` + contentTypes + `worksheet+xml"/>` +
		`<Override PartName="/xl/styles.xml" ContentType="` + contentTypes + `styles+xml"/></Types>`},
	{"_rels/.rels", `<Relationships xmlns="` + packageRels + `"><Relationship Id="rId1" Type="` + relationships + `/officeDocument" Target="xl/workbook.xml"/></Relationships>`},
	{"xl/workbook.xml", `<workbook xmlns="` + mainNamespace + `" xmlns:r="` + relationships + `"><sheets><sheet name="Data" sheetId="1" r:id="rId1"/></sheets></workbook>`},
	{"xl/_rels/workbook.xml.rels", `<Relationships xmlns="` + packageRels + `"><Relationship Id="rId1" Type="` + relationships + `/worksheet" Target="worksheets/sheet1.xml"/>` +
		`<Relationship Id="rId2" Type="` + relationships + `/styles" Target="styles.xml"/></Relationships>`},
}

// writeWorkbook 逐列寫出一張工作表，記憶體用量和列數無關。回傳資料列數，不含標題。
func writeWorkbook(w io.Writer, columns []Column, rows Rows) (count int, err error) {
	// 樣式 0 是 Excel 的預設格式，標題一律用文字格式，所以排第 1。
	used := []string{formats[Text]}
	styles := make([]int, len(columns))
	for i, c := range columns {
		format := c.Format
		if format == "" {
			format = formats[c.Kind]
		}
		if !slices.Contains(used, format) {
			used = append(used, format)
		}
		styles[i] = slices.Index(used, format) + 1
	}

	z := zip.NewWriter(w)
	for _, part := range append(slices.Clone(fixedParts), [2]string{"xl/styles.xml", stylesXML(used)}) {
		out, err := z.Create(part[0])
		if err != nil {
			return 0, err
		}
		if _, err := io.WriteString(out, xmlHead+part[1]); err != nil {
			return 0, err
		}
	}
	part, err := z.Create("xl/worksheets/sheet1.xml")
	if err != nil {
		return 0, err
	}
	b := bufio.NewWriterSize(part, 32<<10) // 寫入錯誤會保留到 Flush 才回報
	_, _ = b.WriteString(xmlHead + `<worksheet xmlns="` + mainNamespace + `"><sheetData>`)
	names := make([]string, len(columns))
	titles, heading := make([]any, len(columns)), make([]int, len(columns))
	for i, c := range columns {
		names[i], titles[i], heading[i] = columnName(i), c.Header, 1
	}
	writeRow(b, 1, names, titles, heading)
	cells := make([]any, len(columns))
	for row, err := range rows {
		if err != nil {
			return count, err
		}
		for i, c := range columns {
			cells[i] = value(row[i], c.Kind)
		}
		count++
		writeRow(b, count+1, names, cells, styles)
	}
	_, _ = b.WriteString(`</sheetData></worksheet>`)
	if err := b.Flush(); err != nil {
		return count, err
	}
	return count, z.Close()
}

// writeRow 寫出一列。空白的儲存格整個省略，Excel 才不會顯示成 0。
func writeRow(b *bufio.Writer, row int, names []string, cells []any, styles []int) {
	number := strconv.Itoa(row)
	_, _ = b.WriteString(`<row r="` + number + `">`)
	for i, v := range cells {
		if v == nil {
			continue
		}
		at := `<c r="` + names[i] + number + `" s="` + strconv.Itoa(styles[i]) + `" t="`
		if n, ok := v.(float64); ok {
			_, _ = b.WriteString(at + `n"><v>` + strconv.FormatFloat(n, 'f', -1, 64) + `</v></c>`)
			continue
		}
		// 一律寫成文字儲存格，內容再怎麼像公式都不會執行。
		_, _ = b.WriteString(at + `inlineStr"><is><t xml:space="preserve">`)
		_ = xml.EscapeText(b, []byte(v.(string)))
		_, _ = b.WriteString(`</t></is></c>`)
	}
	_, _ = b.WriteString(`</row>`)
}

// columnName 是欄位的字母，第 0 欄是 A，第 26 欄是 AA。
func columnName(i int) string {
	name := ""
	for i++; i > 0; i = (i - 1) / 26 {
		name = string(rune('A'+(i-1)%26)) + name
	}
	return name
}

func stylesXML(used []string) string {
	const firstCustom = 164 // 比較小的編號保留給 Excel 內建的格式
	var numbers, cells, escaped strings.Builder
	for i, format := range used {
		escaped.Reset()
		_ = xml.EscapeText(&escaped, []byte(format))
		fmt.Fprintf(&numbers, `<numFmt numFmtId="%d" formatCode="%s"/>`, firstCustom+i, escaped.String())
		fmt.Fprintf(&cells, `<xf numFmtId="%d" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>`, firstCustom+i)
	}
	return fmt.Sprintf(`<styleSheet xmlns="%s"><numFmts count="%d">%s</numFmts>`, mainNamespace, len(used), numbers.String()) +
		`<fonts count="1"><font><sz val="11"/><name val="Calibri"/></font></fonts>` +
		`<fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills>` +
		`<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>` +
		`<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>` +
		fmt.Sprintf(`<cellXfs count="%d"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>%s</cellXfs>`, len(used)+1, cells.String()) +
		`<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>`
}
