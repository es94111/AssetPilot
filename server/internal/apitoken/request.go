package apitoken

import (
	"bytes"
	"encoding/json"
	"io"
	"net/http"
	"net/url"
	"strings"
	"unicode/utf8"

	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
)

// maxBody 對應 MAX_JSON_BODY_BYTES。
const maxBody = 64 << 10

// ReadBody 對應 readJsonBody：最多 64 KiB，而且必須是 JSON 物件。沒有內容時回傳空物件。
// 回傳的錯誤可以直接從處理函式傳回。
func ReadBody(r *http.Request) (jsin.Body, error) {
	raw, err := io.ReadAll(io.LimitReader(r.Body, maxBody+4)) // 多留 BOM 的 3 個位元組
	if err != nil {
		return jsin.Body{}, nil // Node 讀取失敗時當成沒有內容
	}
	raw = bytes.TrimPrefix(raw, []byte("\ufeff")) // request.text() 會去掉 BOM
	if r.ContentLength > maxBody || textSize(raw) > maxBody {
		return nil, Reject(http.StatusRequestEntityTooLarge, "PayloadTooLarge", "請求內容過大")
	}
	if jsin.Trim(string(raw)) == "" {
		return jsin.Body{}, nil
	}
	var body jsin.Body
	// 用第 1 版 encoding/json 的原因見 jsin.Read。null 不會報錯，但 body 是 nil。
	if json.Unmarshal(raw, &body) != nil || body == nil {
		return nil, Reject(http.StatusBadRequest, "ValidationError", "JSON 格式無效")
	}
	return body, nil
}

// textSize 是解碼成文字之後的位元組數，看不懂的位元組會變成 3 個位元組的 U+FFFD。
func textSize(raw []byte) int {
	n := 0
	for _, r := range string(raw) {
		n += utf8.RuneLen(r)
	}
	return n
}

// RequestedLedgerID 對應 readRequestedLedgerId，依序看 X-Ledger-Id 標頭、網址的 ledgerId、
// 本文的 ledgerId，都沒有時是空字串，代表個人帳本。body 沒有讀取時傳 nil。
//
// 幾個來源不同時以前面的為準，不算錯誤，和站內 API 不同。
func RequestedLedgerID(r *http.Request, body jsin.Body) string {
	if id := jsin.Trim(httpapi.Header(r.Header, "X-Ledger-Id")); id != "" {
		return id
	}
	if values := QueryValues(r, "ledgerId"); len(values) > 0 {
		if id := jsin.Trim(values[0]); id != "" {
			return id
		}
	}
	if v := body["ledgerId"]; v != nil {
		return jsin.Trim(jsString(v))
	}
	return ""
}

// QueryValues 對應 searchParams.getAll(name)。
//
// 不能用 r.URL.Query()：它會默默丟掉含有分號或錯誤 % 編碼的參數，
// 指定了帳本卻被當成沒有指定，資料就會寫進個人帳本。
func QueryValues(r *http.Request, name string) []string {
	var out []string
	for pair := range strings.SplitSeq(r.URL.RawQuery, "&") {
		key, value, _ := strings.Cut(pair, "=")
		if pair != "" && formDecode(key) == name {
			out = append(out, formDecode(value))
		}
	}
	return out
}

func formDecode(s string) string {
	s = strings.ReplaceAll(s, "+", " ")
	var b strings.Builder
	for i := 0; i < len(s); i++ {
		if s[i] == '%' && i+2 < len(s) {
			if c, err := url.PathUnescape(s[i : i+3]); err == nil {
				b.WriteString(c)
				i += 2
				continue
			}
		}
		b.WriteByte(s[i])
	}
	return strings.ToValidUTF8(b.String(), "\ufffd")
}
