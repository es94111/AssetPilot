// Package upstream 是向公開資料服務取得 JSON 的共用工具：逾時、錯誤文字、
// 同一份資料同時只抓一次，以及有筆數上限的快取。報價與匯率共用。
package upstream

import (
	"bytes"
	"cmp"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strings"
	"time"
	"unicode/utf16"
)

// maxBody 遠大於最大的一份資料（櫃買全部行情約 5 MiB），只防止異常回應用光記憶體。
const maxBody = 32 << 20

// StatusError 是 2xx 以外的狀態碼。
type StatusError int

func (e StatusError) Error() string { return fmt.Sprintf("HTTP %d", int(e)) }

// Error 的文字和 Node 的 e.message 相同，因為有些 API 會把它放進回應。
// 真正的原因用 errors.Unwrap 取得，只寫進紀錄。
type Error struct {
	Message string
	Cause   error
}

func (e *Error) Error() string { return e.Message }
func (e *Error) Unwrap() error { return e.Cause }

// sameHost 比對主機與連接埠。大小寫不同、有沒有寫出 :443，都是同一台。
func sameHost(a, b *url.URL) bool {
	return strings.EqualFold(a.Hostname(), b.Hostname()) && cmp.Or(a.Port(), "443") == cmp.Or(b.Port(), "443")
}

// Get 送出 GET 並讀完內容，對應 fetch(url, { headers, signal: AbortSignal.timeout(timeout) })。
// 期限包含讀取內容的時間。狀態碼不是 2xx 時回傳 StatusError。
func Get(ctx context.Context, client *http.Client, timeout time.Duration, address string, headers map[string]string) ([]byte, error) {
	ctx, cancel := context.WithTimeout(ctx, timeout)
	defer cancel()
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, address, nil)
	if err != nil {
		return nil, failed(err)
	}
	// Node 的 fetch 預設送出 node。不送標準庫自己的名稱，避免被對方的防護擋下。
	req.Header.Set("User-Agent", "node")
	for name, value := range headers {
		req.Header.Set(name, value)
	}
	// 報價服務可能在同一站調整路徑。不能換站、降級為 HTTP，或讓標準庫把
	// 含有匯率金鑰的網址當作 Referer。保留呼叫端的限制與標準庫的轉址上限。
	local := *client
	local.CheckRedirect = func(next *http.Request, via []*http.Request) error {
		if len(via) >= 10 || next.URL.Scheme != "https" || !sameHost(next.URL, req.URL) || next.URL.User != nil {
			return http.ErrUseLastResponse
		}
		if req.Header.Get("Referer") == "" {
			next.Header.Del("Referer")
		}
		if client.CheckRedirect != nil {
			return client.CheckRedirect(next, via)
		}
		return nil
	}
	res, err := local.Do(req)
	if err != nil {
		return nil, failed(err)
	}
	defer func() { _ = res.Body.Close() }()
	if res.StatusCode < 200 || res.StatusCode > 299 {
		return nil, StatusError(res.StatusCode)
	}
	b, err := io.ReadAll(io.LimitReader(res.Body, maxBody+1))
	if err != nil {
		return nil, failed(err)
	}
	if len(b) > maxBody {
		return nil, failed(errors.New("回應內容過大"))
	}
	return bytes.TrimPrefix(b, []byte("\ufeff")), nil // response.json() 會略過 BOM
}

func failed(err error) error {
	// url.Error 帶有完整網址，匯率服務的金鑰就在裡面，不能留在錯誤裡。
	var u *url.Error
	if errors.As(err, &u) {
		err = u.Err
	}
	var timeout interface{ Timeout() bool }
	if errors.Is(err, context.DeadlineExceeded) || errors.As(err, &timeout) && timeout.Timeout() {
		return &Error{"The operation was aborted due to timeout", err}
	}
	return &Error{"fetch failed", err}
}

// GetJSON 取得內容並解析成 any，規則和 JavaScript 的 JSON.parse 相同（重複欄位取最後一個）。
func GetJSON(ctx context.Context, client *http.Client, timeout time.Duration, address string, headers map[string]string) (any, error) {
	b, err := Get(ctx, client, timeout, address, headers)
	if err != nil {
		return nil, err
	}
	return Parse(b)
}

// Parse 對應 response.json()。
func Parse(b []byte) (any, error) {
	var v any
	if err := json.Unmarshal(b, &v); err != nil {
		return nil, &Error{syntaxMessage(b), err}
	}
	return v, nil
}

// syntaxMessage 重現 V8 對「一開始就不是 JSON」的錯誤文字，例如對方回傳 HTML 的維護頁。
// 開頭正確、後面才壞掉的內容只有大致說明，不和 V8 逐字相同。
func syntaxMessage(b []byte) string {
	text := utf16.Encode([]rune(string(b)))
	at := 0
	for at < len(text) && (text[at] == ' ' || text[at] == '\t' || text[at] == '\n' || text[at] == '\r') {
		at++
	}
	if at == len(text) {
		return "Unexpected end of JSON input"
	}
	if c := text[at]; c < 0x80 && bytes.IndexByte([]byte(`{["-0123456789tfn`), byte(c)) >= 0 {
		return "Unexpected token in JSON"
	}
	const around = 10
	from, to, before, after := 0, len(text), "", ""
	if len(text) > 2*around {
		if at >= around {
			from, before = at-around, "..."
		}
		if at < around || at < len(text)-around {
			to, after = at+around, "..."
		}
	}
	return fmt.Sprintf(`Unexpected token '%s', %s"%s"%s is not valid JSON`,
		string(utf16.Decode(text[at:at+1])), before, string(utf16.Decode(text[from:to])), after)
}
