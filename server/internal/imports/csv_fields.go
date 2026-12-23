package imports

import (
	"math"
	"regexp"
	"strconv"
	"strings"
	"time"

	"github.com/es94111/AssetPilot/server/internal/jsin"
)

// 順序和 lib/csvReconciliationParser.ts 一致。斜線日期有歧義時先試月／日／年。
var dateLayouts = []struct{ format, layout string }{
	{"YYYY-MM-DD", "2006-1-2"},
	{"YYYY/MM/DD", "2006/1/2"},
	{"YYYYMMDD", "20060102"},
	{"YYYY年MM月DD日", "2006年1月2日"},
	{"MM/DD/YYYY", "1/2/2006"},
	{"DD/MM/YYYY", "2/1/2006"},
	{"DD-MM-YYYY", "2-1-2006"},
}

func csvDate(s, format string) string {
	s = jsin.Trim(s)
	for _, pattern := range dateLayouts {
		if format != "auto" && format != pattern.format {
			continue
		}
		// Node 用 Date.UTC 建立日期後核對原年份，0000～0099 會比對失敗。
		if d, err := time.Parse(pattern.layout, s); err == nil && d.Year() >= 100 {
			return d.Format(time.DateOnly)
		}
	}
	return ""
}

var (
	csvNumber      = regexp.MustCompile(`^[+-]?(?:[0-9]+\.?[0-9]*|\.[0-9]+)$`)
	currencyPrefix = regexp.MustCompile(`^([+-]?)[$€£¥₩]`)
)

func numericText(s string, formulaCheck bool) string {
	s = strings.Map(func(r rune) rune {
		if jsin.IsSpace(r) || (formulaCheck && r == ',') {
			return -1
		}
		return r
	}, s)
	s = currencyPrefix.ReplaceAllString(s, "$1")
	return strings.ReplaceAll(s, ",", "")
}

func csvAmount(raw string) (float64, bool) {
	v := jsin.Trim(raw)
	if len(v) >= 2 && v[0] == '(' && v[len(v)-1] == ')' && !strings.ContainsAny(v, "\n\r\u2028\u2029") {
		v = "-" + v[1:len(v)-1]
	}
	v = numericText(v, false)
	if !csvNumber.MatchString(v) {
		return 0, false
	}
	amount, err := strconv.ParseFloat(v, 64)
	return amount, err == nil && amount != 0 && !math.IsInf(amount, 0)
}

func formulaPrefix(s string) bool {
	return s != "" && strings.IndexByte("=+-@", s[0]) >= 0
}

// 自家匯出加上的單引號要還原。第三方檔案只去除公式前綴，不能反轉負數的借貸方向。
func neutralizeCSV(s string) string {
	if strings.HasPrefix(s, "'") && formulaPrefix(s[1:]) {
		return s[1:]
	}
	s = strings.TrimLeft(s, "\t\r")
	if formulaPrefix(s) && !csvNumber.MatchString(numericText(s, true)) {
		return s[1:]
	}
	return s
}

// Node 接受引號前的空白、不等長的列和未閉合的尾欄。空行不計入列號。
func parseDelimited(text, delimiter string) [][]string {
	text = strings.TrimPrefix(text, "\ufeff")
	text = strings.ReplaceAll(strings.ReplaceAll(text, "\r\n", "\n"), "\r", "\n")
	var rows [][]string
	var cells []string
	var field strings.Builder
	quoted, escaped := false, false
	endField := func() {
		cells = append(cells, jsin.Trim(field.String()))
		field.Reset()
	}
	endRow := func() {
		endField()
		if len(cells) > 1 || cells[0] != "" {
			rows = append(rows, cells)
		}
		cells = nil
	}
	for i, r := range text {
		switch {
		case escaped:
			escaped = false
		case quoted:
			if r != '"' {
				field.WriteRune(r)
			} else if i+1 < len(text) && text[i+1] == '"' {
				field.WriteByte('"')
				escaped = true
			} else {
				quoted = false
			}
		case r == '"' && jsin.Trim(field.String()) == "":
			quoted = true
			field.Reset()
		case r <= 0xffff && string(r) == delimiter:
			endField()
		case r == '\n':
			endRow()
		default:
			field.WriteRune(r)
		}
	}
	endRow()
	return rows
}
