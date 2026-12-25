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

// parseDelimited 把文字切成一列一列。接受引號前的空白和不等長的列，空行不計入列號。
//
// 只有在一格最前面的引號才算開頭。broken 是引號沒有關好的列，從 1 起算：檔案結束時還沒關，
// 或跨了好幾列才關、後面又不是接著分隔符號，也就是關到別列的引號。這時中間幾列都被併進來了，不能當成一筆。
// 規則和網頁 lib/csvRows.ts 的 splitRecords 相同。Node 不檢查，會默默少掉後面的資料。
func parseDelimited(text, delimiter string) (rows [][]string, broken []int) {
	text = strings.TrimPrefix(text, "\ufeff")
	text = strings.ReplaceAll(strings.ReplaceAll(text, "\r\n", "\n"), "\r", "\n")
	var cells []string
	var field strings.Builder
	quoted, escaped := false, false
	wrapped, closed, bad := false, false, false // 這一格的引號裡換過行、引號已經關了、這一列有問題
	endField := func() {
		cells = append(cells, jsin.Trim(field.String()))
		field.Reset()
		wrapped, closed = false, false
	}
	endRow := func() {
		endField()
		if len(cells) > 1 || cells[0] != "" || bad {
			rows = append(rows, cells)
			if bad {
				broken = append(broken, len(rows))
			}
		}
		cells, bad = nil, false
	}
	for i, r := range text {
		switch {
		case escaped:
			escaped = false
		case quoted:
			wrapped = wrapped || r == '\n'
			if r != '"' {
				field.WriteRune(r)
			} else if i+1 < len(text) && text[i+1] == '"' {
				field.WriteByte('"')
				escaped = true
			} else {
				quoted, closed = false, true
			}
		case r == '"' && !closed && jsin.Trim(field.String()) == "":
			quoted = true
			field.Reset()
		case r <= 0xffff && string(r) == delimiter:
			endField()
		case r == '\n':
			endRow()
		default:
			bad = bad || closed && wrapped && !jsin.IsSpace(r)
			field.WriteRune(r)
		}
	}
	bad = bad || quoted
	endRow()
	return rows, broken
}
