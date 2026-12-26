// Package parity 把同一組請求送給 Node 與 Go，比對回應是否相同。
package parity

import (
	"bytes"
	"encoding/json/jsontext"
	"encoding/json/v2"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"time"

	"github.com/cockroachdb/apd/v3"

	"github.com/es94111/AssetPilot/server/internal/station"
)

// ExactNumbers preserves JSON number tokens in untyped fields, including nested
// expectations and the fields alongside a credential that is masked before comparison.
var ExactNumbers = json.WithUnmarshalers(json.UnmarshalFromFunc(func(dec *jsontext.Decoder, dst *any) error {
	if dec.PeekKind() == '0' {
		*dst = jsontext.Value(nil)
	}
	return errors.ErrUnsupported
}))

type Case struct {
	Provider     string            `json:"provider,omitempty"`
	Passkey      string            `json:"passkey,omitempty"`
	Replay       string            `json:"replay,omitempty"`
	Form         map[string]string `json:"form,omitempty"`
	Sheet        string            `json:"sheet,omitempty"`
	Issued       string            `json:"issued,omitempty"`
	Raw          []byte            `json:"raw,omitempty"`
	ExpectEmpty  bool              `json:"expectEmpty,omitempty"`
	Expect       map[string]any    `json:"expect,omitempty"`
	ExpectStatus int               `json:"expectStatus,omitempty"`
	Name         string            `json:"name"`
	Method       string            `json:"method"`
	Path         string            `json:"path"`
	Headers      map[string]string `json:"headers,omitempty"`
	Body         jsontext.Value    `json:"body,omitempty"`
	Save         map[string]string `json:"save,omitempty"`       // 變數名 → 回應欄位，例如 {"acc": "/id"}，寫法見 lookupText
	Timestamps   []string          `json:"timestamps,omitempty"` // 格式檢查與逐欄比對都要通過
	// Messages 是 Go 刻意換成固定訊息的欄位，例如不送出資料庫的原文。兩邊都要有文字，但不必相同。
	Messages []string `json:"messages,omitempty"`
	// Added 是 Go 新增、Node 沒有的欄位，清單的位置寫成 *，例如 /stocks/*/quoteDate。只放行 Node 沒有而 Go 有的情況。
	// 寫成 /apis/+ 時，Go 可以在這份清單的最後多放幾筆。
	Added []string `json:"added,omitempty"`
	// Changed 是 Go 刻意改變算法的金額，寫法和 Added 相同，也可以指定清單的某個位置。兩邊都要是數字，但不必相同。
	Changed []string `json:"changed,omitempty"`
}

type Side struct {
	Name string // 訊息裡的站名，沒填時依位置為 Node 或 Go
	// Mark 在送出第 i 個請求前呼叫，之後產生的識別碼才知道屬於哪個請求。
	Mark func(i int) error
	// Served 是每個請求由誰處理，內容來自 station.RouteHeader。只有 Go 站會填。
	Served []string
	// Inspect the unmodified HTTP response before decoding files, masking fields or comparing sides.
	Inspect  func(name string, req *http.Request, res *http.Response, body []byte)
	Receipts []Receipt
	Inputs   map[string]string // 測試環境提供的變數，不從回應中取代
	Base     string
	HTTP     *http.Client
	devices  map[string]testDevice
	backup   []byte
	bundle   []byte
	vars     map[string]string // Node 與 Go 產生的 ID 不同，各自記住
}

var compared = []string{"Content-Type", "Location", "Retry-After", "Cache-Control", "Content-Disposition", "Www-Authenticate", "Access-Control-Allow-Origin"}

type result struct {
	issued string
	route  string
	status int
	header http.Header
	body   []byte
}

var placeholder = regexp.MustCompile(`[{][{]([A-Za-z][A-Za-z0-9_]*)[}][}]`)

func (s *Side) send(c Case) (result, error) {
	var missingInput string
	fill := func(x string) string {
		return placeholder.ReplaceAllStringFunc(x, func(key string) string {
			name := key[2 : len(key)-2]
			if name == "base" {
				return s.Base
			}
			if v, ok := s.vars[name]; ok {
				return v
			}
			if v, ok := s.Inputs[name]; ok && v != "" {
				return v
			}
			missingInput = name
			return ""
		})
	}
	if c.Provider != "" {
		body, err := s.providerRequest(c)
		if err != nil {
			return result{}, err
		}
		c.Body = body
	}
	if c.Passkey != "" {
		body, err := s.passkeyRequest(c)
		if err != nil {
			return result{}, err
		}
		c.Body = body
	}
	var payload io.Reader = strings.NewReader(fill(string(c.Body)))
	if c.Form != nil {
		if c.Raw != nil || len(c.Body) > 0 {
			return result{}, fmt.Errorf("%s：表單不可與其他內容併用", c.Name)
		}
		values := url.Values{}
		for name, value := range c.Form {
			values.Set(name, fill(value))
		}
		payload = strings.NewReader(values.Encode())
	}
	if c.Raw != nil {
		if len(c.Body) != 0 {
			return result{}, fmt.Errorf("%s：不可同時指定原始內容及 JSON", c.Name)
		}
		payload = bytes.NewReader(c.Raw)
	}
	var replayType string
	if c.Replay != "" {
		buf, contentType, err := s.replayArchive(c)
		if err != nil {
			return result{}, err
		}
		payload, replayType = buf, contentType
	}
	req, err := http.NewRequest(c.Method, s.Base+fill(c.Path), payload)
	if err != nil {
		return result{}, fmt.Errorf("%s：請求格式錯誤", c.Name)
	}
	if len(c.Body) > 0 {
		req.Header.Set("Content-Type", "application/json")
	}
	if c.Form != nil {
		req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	}
	if c.Issued == "apb" {
		req.Header.Set("Accept-Encoding", "identity")
	}
	if replayType != "" {
		req.Header.Set("Content-Type", replayType)
	}
	for k, v := range c.Headers {
		req.Header.Set(k, fill(v))
	}
	if missingInput != "" {
		return result{}, fmt.Errorf("%s：缺少變數 %s", c.Name, missingInput)
	}
	res, err := s.HTTP.Do(req)
	if err != nil {
		// The client error can contain an entire URL, including one-use codes.
		return result{}, fmt.Errorf("%s：無法完成 HTTP 請求", c.Name)
	}
	b, err := io.ReadAll(res.Body)
	if closeErr := res.Body.Close(); err == nil {
		err = closeErr
	}
	if err != nil {
		return result{}, err
	}
	route := res.Header.Get(station.RouteHeader)
	res.Header.Del(station.RouteHeader)
	s.Served = append(s.Served, route)
	if s.Inspect != nil {
		s.Inspect(c.Name, req, res, b)
	}
	if c.ExpectStatus != 0 && res.StatusCode != c.ExpectStatus {
		return result{}, fmt.Errorf("%s：預期 %d，收到 %d", c.Name, c.ExpectStatus, res.StatusCode)
	}
	if c.ExpectEmpty && len(b) != 0 {
		return result{}, fmt.Errorf("%s：預期回應本文為空", c.Name)
	}
	if c.Sheet != "" {
		cells, err := readSheet(c.Sheet, res.Header.Get("Content-Type"), b)
		if err != nil {
			return result{}, fmt.Errorf("%s：無法讀取匯出檔", c.Name)
		}
		b, err = json.Marshal(cells)
		if err != nil {
			return result{}, fmt.Errorf("%s：無法比對儲存格", c.Name)
		}
	}
	var issued string
	rawResponse := b
	check := b
	// MCP initialize has one JSON-RPC result in a server-sent event. Keep
	// comparing the original event stream, including event names and framing.
	if strings.HasPrefix(res.Header.Get("Content-Type"), "text/event-stream") && len(c.Expect) > 0 {
		var events [][]byte
		for line := range bytes.SplitSeq(b, []byte("\n")) {
			if data, ok := bytes.CutPrefix(line, []byte("data:")); ok {
				events = append(events, bytes.TrimSpace(data))
			}
		}
		if len(events) != 1 {
			return result{}, fmt.Errorf("%s：預期單筆 MCP 事件", c.Name)
		}
		check = events[0]
	}
	if c.Method == "GET" && c.Path == "/api/account/data-bundle" && res.StatusCode == 200 {
		if res.Header.Get("Content-Type") != "application/zip" || !bytes.HasPrefix(b, []byte("PK\x03\x04")) {
			return result{}, fmt.Errorf("%s：缺少 ZIP 備份", c.Name)
		}
		s.bundle = b
	}
	if c.Issued == "apb" {
		b, issued, err = s.captureBackup(c, res, b)
		if err != nil {
			return result{}, err
		}
	} else if c.Issued == "oauth-code" {
		code, ok := callbackCode(b, c.Form)
		if !ok {
			return result{}, fmt.Errorf("%s：授權回傳網址或授權碼不符", c.Name)
		}
		issued = code
		check, err = json.Marshal(map[string]string{"code": code})
		if err != nil {
			return result{}, err
		}
	} else if slices.Contains([]string{"challenge", "ticket", "nonce", "google", "notice", "recovery-codes", "recovery-session"}, c.Issued) {
		var ok bool
		b, issued, ok = identityResponse(res, b, c.Issued)
		if !ok {
			return result{}, fmt.Errorf("%s：一次性驗證資料或綁定 Cookie 格式錯誤", c.Name)
		}
	} else if c.Issued == "oauth-access" {
		var token struct {
			Access string `json:"access_token"`
		}
		if json.Unmarshal(b, &token) != nil || !validOpaque(token.Access, "ap_mcp_oauth_access_") {
			return result{}, fmt.Errorf("%s：授權權杖格式錯誤", c.Name)
		}
		issued = token.Access
	} else if c.Issued != "" {
		var ok bool
		b, issued, ok = redactIssued(b, c.Issued)
		if !ok {
			return result{}, fmt.Errorf("%s：新憑證格式或前綴不正確", c.Name)
		}
		check = b
	}
	if len(c.Timestamps) > 0 || len(c.Expect) > 0 {
		var obj any
		if json.Unmarshal(check, &obj, ExactNumbers) != nil {
			return result{}, fmt.Errorf("%s：無法檢查 JSON 欄位", c.Name)
		}
		for ptr, want := range c.Expect {
			if value, ok := want.(string); ok {
				want = fill(value)
			}
			got, ok := lookup(obj, ptr)
			if !ok {
				got = missing{}
			}
			var detail string
			walk(ptr, want, got, func(at string, want, got any) {
				if detail == "" {
					detail = fmt.Sprintf("%s %s", at, contrast("預期", want, "收到", got))
				}
			})
			if missingInput != "" || !ok || detail != "" {
				return result{}, fmt.Errorf("%s：欄位 %s 不符合預期（%s）", c.Name, ptr, detail)
			}
		}
		for _, ptr := range c.Timestamps {
			v, ok := lookup(obj, ptr)
			if !ok || !validTime(v) {
				return result{}, fmt.Errorf("%s：%s 須為毫秒整數或 ISO 時間", c.Name, ptr)
			}
		}
	}
	for name, ptr := range c.Save {
		var v any
		if json.Unmarshal(check, &v, ExactNumbers) != nil {
			return result{}, fmt.Errorf("%s：回應不是 JSON，無法取出 %s", c.Name, ptr)
		}
		got, ok := lookupText(v, ptr)
		if c.Issued == "recovery-session" && ptr == "@recoveryToken" {
			got, ok = issued, true
		}
		if !ok {
			return result{}, fmt.Errorf("%s：回應沒有 %s", c.Name, ptr)
		}
		if s.vars == nil {
			s.vars = map[string]string{}
		}
		id, ok := got.(string)
		if !ok || id == "" {
			return result{}, fmt.Errorf("%s：%s 缺少有效 ID", c.Name, ptr)
		}
		s.vars[name] = id
	}
	s.recordReceipts(c, res, rawResponse, issued)
	return result{issued: issued, route: route, status: res.StatusCode, header: res.Header, body: b}, nil
}

// Verify the generated value before replacing just its JSON field. Public prefixes
// must match the returned value and are saved separately to check later responses.
func redactIssued(body []byte, kind string) ([]byte, string, bool) {
	field, prefix, short := "secret", "", ""
	switch kind {
	case "api":
		prefix, short = "ap_api_", "/token/prefix"
	case "webhook":
		prefix, short = "whsec_", "/subscription/secretPrefix"
	case "oauth-client":
		field, prefix = "client_secret", "ap_mcp_client_secret_"
	case "mcp":
		field, prefix = "token", "ap_mcp_"
	default:
		return nil, "", false
	}
	var obj map[string]any
	if json.Unmarshal(body, &obj, ExactNumbers) != nil {
		return nil, "", false
	}
	value, _ := obj[field].(string)
	if !validOpaque(value, prefix) {
		return nil, "", false
	}
	if short != "" {
		if got, exists := lookup(obj, short); !exists || got != value[:14] {
			return nil, "", false
		}
	}
	obj[field] = "[redacted]"
	filtered, err := json.Marshal(obj)
	return filtered, value, err == nil
}

func validTime(v any) bool {
	switch x := v.(type) {
	case jsontext.Value:
		d, _, err := apd.NewFromString(string(x))
		if err != nil {
			return false
		}
		ms, err := d.Int64()
		return err == nil && ms >= 1e12 && ms < 1e13
	case string:
		_, err := time.Parse(time.RFC3339Nano, x)
		return err == nil
	}
	return false
}

// Compare cookie attributes without retaining the token. Both stations use the
// same clock. Expires is significant, as is the case of a cookie path.
func cookies(h http.Header) ([]string, bool) {
	var out []string
	for _, line := range h.Values("Set-Cookie") {
		cookie, err := http.ParseSetCookie(line)
		if err != nil {
			return nil, false
		}
		var attrs []string
		for _, part := range strings.Split(line, ";")[1:] {
			part = strings.TrimSpace(part)
			if part == "" {
				continue
			}
			name, value, hasValue := strings.Cut(part, "=")
			name = strings.ToLower(name)
			switch name {
			case "domain", "samesite", "priority":
				value = strings.ToLower(value)
			case "expires":
				expiry, err := http.ParseTime(value)
				if err != nil {
					return nil, false
				}
				value = expiry.UTC().Format(http.TimeFormat)
			}
			if hasValue {
				name += "=" + value
			}
			attrs = append(attrs, name)
		}
		slices.Sort(attrs)
		out = append(out, fmt.Sprintf("%q %t %q", cookie.Name, cookie.Value != "", attrs))
	}
	slices.Sort(out)
	return out, true
}

func escape(k string) string {
	return strings.ReplaceAll(strings.ReplaceAll(k, "~", "~0"), "/", "~1")
}

// lookupText 的 ptr 可以用 | 接第二個位置，代表第一個位置是一段 JSON 文字，要再往裡面找。
// MCP 工具的結果是這種格式，例如 /result/content/0/text|/id。
func lookupText(v any, ptr string) (any, bool) {
	outer, inner, nested := strings.Cut(ptr, "|")
	got, ok := lookup(v, outer)
	if !nested || !ok {
		return got, ok
	}
	text, _ := got.(string)
	var content any // 不能重複使用 v，json/v2 會把新內容併進原本的物件
	if json.Unmarshal([]byte(text), &content, ExactNumbers) != nil {
		return nil, false
	}
	return lookup(content, inner)
}

// Resolve a JSON Pointer, including array indices and escaped keys.
func lookup(v any, ptr string) (any, bool) {
	if ptr == "" {
		return v, true
	}
	if !strings.HasPrefix(ptr, "/") {
		return nil, false
	}
	for _, part := range strings.Split(ptr[1:], "/") {
		k := strings.ReplaceAll(strings.ReplaceAll(part, "~1", "/"), "~0", "~")
		if escape(k) != part {
			return nil, false
		}
		switch parent := v.(type) {
		case map[string]any:
			var ok bool
			if v, ok = parent[k]; !ok {
				return nil, false
			}
		case []any:
			i, err := strconv.Atoi(k)
			if err != nil || i < 0 || i >= len(parent) || strconv.Itoa(i) != k {
				return nil, false
			}
			v = parent[i]
		default:
			return nil, false
		}
	}
	return v, true
}
