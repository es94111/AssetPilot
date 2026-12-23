// Package export 產生 CSV 與 Excel 下載檔，對應 lib/xlsxExport.ts 與各匯出端點共用的部分。
package export

import (
	"bytes"
	"iter"
	"math"
	"net/http"
	"regexp"
	"strings"
	"time"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/textx"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// Kind 是 Excel 欄位的型別。CSV 不分型別。
type Kind int

const (
	Text Kind = iota
	Number
	Date     // 只接受 YYYY-MM-DD
	DateTime // 毫秒或 ISO 8601
)

var formats = map[Kind]string{Text: "@", Number: "#,##0.00", Date: "yyyy-mm-dd", DateTime: "yyyy-mm-dd hh:mm:ss"}

// Column 是一欄的標題與型別。Format 是空字串時用型別的預設格式。
type Column struct {
	Header string
	Kind   Kind
	Format string
}

// Rows 逐列提供資料，每列的欄數和 Columns 相同。出錯時最後一次帶著 error。
// 儲存格可以是 nil、文字、數字，或它們的指標，見 audit.BuildCSV。
type Rows = iter.Seq2[[]any, error]

// File 是一份匯出。
type File struct {
	Name    string // 檔名開頭，後面會加上日期
	Action  string // 稽核的動作，例如 export_accounts
	Columns []Column
	Rows    Rows
	// Range 是稽核要記錄的日期範圍，沒有這個條件的匯出留 nil。
	Range *[2]string
}

// IsExcel 對應 resolveExportFormat，其他格式一律當成 CSV。CSV 與 Excel 的排序可能不同，
// 呼叫端先用它決定要怎麼查詢。
func IsExcel(r *http.Request) bool {
	format := apitoken.QueryValues(r, "format")
	return len(format) > 0 && format[0] == "xlsx"
}

type metadata struct {
	Rows     int     `json:"rows"`
	ByteSize *int    `json:"byteSize,omitzero"`
	Filename string  `json:"filename,omitzero"`
	DateFrom *string `json:"dateFrom,omitzero"`
	DateTo   *string `json:"dateTo,omitzero"`
	Format   string  `json:"format"`
}

// Respond 產生下載回應並寫入稽核。資料全部讀完才開始送出，讀取失敗時可以正常回報錯誤。
//
// Excel 只在記憶體保留壓縮後的檔案，10 萬筆交易約數 MB。稽核在使用者完整收到檔案之後才寫，
// 中途取消時記為 cancelled。
func Respond(r *http.Request, d *core.Deps, id auth.Identity, f File) (*httpapi.Response, error) {
	excel := IsExcel(r)
	name := f.Name + "-" + d.Now().UTC().Format("20060102") + ".csv"
	if excel {
		name = strings.TrimSuffix(name, "csv") + "xlsx"
	}
	meta := metadata{Format: "csv"}
	if f.Range != nil {
		meta.DateFrom, meta.DateTo = &f.Range[0], &f.Range[1]
	}
	record := func(result string) {
		e := audit.Entry{UserID: id.ActorID, LedgerID: id.SharedLedgerID(), Role: "user", Action: f.Action, Result: result, Metadata: meta}
		if id.IsAdmin {
			e.Role = "admin"
		}
		e.IPAddress, e.UserAgent = d.Audit.Client(r)
		d.Audit.WriteOperation(r.Context(), e)
	}
	header := http.Header{"Content-Disposition": {`attachment; filename="` + name + `"`}}

	if !excel {
		var rows [][]any
		for row, err := range f.Rows {
			if err != nil {
				return nil, err
			}
			rows = append(rows, row)
		}
		titles := make([]string, len(f.Columns))
		for i, c := range f.Columns {
			titles[i] = c.Header
		}
		body := []byte(audit.BuildCSV(titles, rows))
		meta.Rows, meta.ByteSize = len(rows), new(len(body))
		record("success")
		header.Set("Content-Type", "text/csv; charset=utf-8")
		return &httpapi.Response{Status: http.StatusOK, Header: header, Body: body}, nil
	}

	var file bytes.Buffer
	count, err := writeWorkbook(&file, f.Columns, f.Rows)
	if err != nil {
		return nil, err
	}
	meta.Rows, meta.Filename, meta.Format = count, name, "xlsx"
	header.Set("Content-Type", "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet")
	return &httpapi.Response{Status: http.StatusOK, Header: header, Stream: func(w http.ResponseWriter) error {
		// nosemgrep: go.lang.security.audit.xss.no-direct-write-to-responsewriter.no-direct-write-to-responsewriter -- 內容是 Excel 檔，類型固定
		if _, err := w.Write(file.Bytes()); err != nil {
			record("cancelled")
			return err
		}
		record("success")
		return nil
	}}, nil
}

// value 對應 cellValue，看不懂的內容是 nil。
func value(v any, kind Kind) any {
	v = plain(v)
	if v == nil {
		return nil
	}
	switch kind {
	case Date:
		if s, ok := v.(string); ok {
			return serial(dateOnly(s))
		}
		return nil
	case DateTime:
		return serial(moment(v))
	case Number:
		n := jsin.Number(v)
		if v == "" || math.IsNaN(n) || math.IsInf(n, 0) {
			return nil
		}
		return n
	}
	text := jsin.Text(v)
	if text == "" {
		return nil
	}
	if strings.IndexByte("=+-@", text[0]) >= 0 {
		text = "'" + text // 開啟檔案時不會當成公式執行，和 CSV 相同
	}
	return text
}

// plain 去掉指標，並把整數統一成 float64，和 JavaScript 相同。
func plain(v any) any {
	switch x := v.(type) {
	case *string:
		if x != nil {
			return *x
		}
	case *float64:
		if x != nil {
			return *x
		}
	case *int64:
		if x != nil {
			return float64(*x)
		}
	case int64:
		return float64(x)
	case int:
		return float64(x)
	default:
		return v
	}
	return nil
}

var dateText = regexp.MustCompile(`^\d{4}-\d{2}-\d{2}$`)

func dateOnly(s string) (time.Time, bool) {
	s = textx.Trim(s)
	if !dateText.MatchString(s) {
		return time.Time{}, false
	}
	at, err := time.Parse(time.DateOnly, s)
	return at, err == nil
}

// moment 對應 parseDateTime。文字只接受 ISO 8601，Node 還會猜測其他寫法。
func moment(v any) (time.Time, bool) {
	switch x := v.(type) {
	case float64:
		const limit = 8.64e15 // JavaScript 的 Date 能表示的範圍
		if math.IsNaN(x) || math.Abs(x) > limit {
			return time.Time{}, false
		}
		return time.UnixMilli(int64(x)), true
	case string:
		if at, ok := dateOnly(x); ok {
			return at, true
		}
		if at, err := time.Parse(time.RFC3339, x); err == nil {
			return at, true
		}
		text, err := usertime.ParseISO(x)
		if err != nil {
			return time.Time{}, false
		}
		at, err := time.Parse(time.RFC3339, text)
		return at, err == nil
	}
	return time.Time{}, false
}

// serial 是 Excel 的日期序列值，1970-01-01 是 25569。
func serial(at time.Time, ok bool) any {
	if !ok {
		return nil
	}
	return float64(at.UnixMilli())/86_400_000 + 25_569
}
