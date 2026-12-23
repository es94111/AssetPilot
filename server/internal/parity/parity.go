// Package parity 把同一組請求送給 Node 與 Go，比對回應是否相同。
package parity

import (
	"bytes"
	"encoding/json/jsontext"
	"encoding/json/v2"
	"fmt"
	"io"
	"maps"
	"net/http"
	"net/url"
	"reflect"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"time"
)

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
	Save         map[string]string `json:"save,omitempty"`   // 變數名 → 回應欄位，例如 {"acc": "/id"}
	Ignore       []string          `json:"ignore,omitempty"` // 只忽略明確列出的欄位，例如 "/createdAt"
}

type Side struct {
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
	} else if slices.Contains([]string{"challenge", "ticket", "nonce", "google", "apple", "notice", "recovery-codes", "recovery-session"}, c.Issued) {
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
	if len(c.Ignore) > 0 || len(c.Expect) > 0 {
		var obj any
		if json.Unmarshal(check, &obj) != nil {
			return result{}, fmt.Errorf("%s：無法檢查 JSON 欄位", c.Name)
		}
		for ptr, want := range c.Expect {
			if value, ok := want.(string); ok {
				want = fill(value)
			}
			got, ok := lookup(obj, ptr)
			if missingInput != "" || !ok || !reflect.DeepEqual(got, want) {
				return result{}, fmt.Errorf("%s：欄位 %s 不符合預期", c.Name, ptr)
			}
		}
		for _, ptr := range c.Ignore {
			v, ok := lookup(obj, ptr)
			if !ok || !validTime(v) {
				return result{}, fmt.Errorf("%s：%s 須為毫秒整數或 ISO 時間", c.Name, ptr)
			}
		}
	}
	for name, ptr := range c.Save {
		var v any
		if json.Unmarshal(check, &v) != nil {
			return result{}, fmt.Errorf("%s：回應不是 JSON，無法取出 %s", c.Name, ptr)
		}
		got, ok := lookup(v, ptr)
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
	return result{issued: issued, status: res.StatusCode, header: res.Header, body: b}, nil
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
	if json.Unmarshal(body, &obj) != nil {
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
	case float64:
		return x >= 1e12 && x < 1e13 && x == float64(int64(x))
	case string:
		_, err := time.Parse(time.RFC3339Nano, x)
		return err == nil
	}
	return false
}

// Run 回傳所有差異；空的代表完全相同。
func Run(node, goSide *Side, cases []Case) ([]string, error) {
	var diffs []string
	for _, c := range cases {
		a, err := node.send(c)
		if err != nil {
			return diffs, fmt.Errorf("Node：%w", err)
		}
		b, err := goSide.send(c)
		if err != nil {
			return diffs, fmt.Errorf("Go：%w", err)
		}
		if c.Issued != "" && a.issued == b.issued {
			return diffs, fmt.Errorf("%s：兩個測試站產生了相同憑證", c.Name)
		}
		add := func(what string, x, y any) {
			diffs = append(diffs, fmt.Sprintf("[%s] %s：Node=%v Go=%v", c.Name, what, x, y))
		}
		if a.status != b.status {
			add("狀態碼", a.status, b.status)
		}
		for _, h := range compared {
			if x, y := a.header.Get(h), b.header.Get(h); x != y {
				add("標頭 "+h, x, y)
			}
		}
		if x, y := cookies(a.header), cookies(b.header); x != y {
			add("Set-Cookie", x, y)
		}
		x, y := reveal(a.body, node.vars), reveal(b.body, goSide.vars)
		var va, vb any
		if json.Unmarshal(x, &va) != nil || json.Unmarshal(y, &vb) != nil {
			if !bytes.Equal(x, y) {
				add("內容", len(x), len(y))
			}
			continue
		}
		walk("", va, vb, func(p string, x, y any) {
			if !slices.Contains(c.Ignore, p) || fmt.Sprintf("%T", x) != fmt.Sprintf("%T", y) {
				add(p, x, y)
			}
		})
	}
	return diffs, nil
}

// reveal 把各自的 ID 換回變數名，兩邊才能比。
func reveal(b []byte, vars map[string]string) []byte {
	for k, v := range vars {
		if len(v) >= 8 {
			b = bytes.ReplaceAll(b, []byte(v), []byte("{{"+k+"}}"))
		}
	}
	return b
}

type missing struct{}

func (missing) String() string { return "（沒有這個欄位）" }

// walk 逐欄比較，會分辨「null」與「沒有這個欄位」、"1" 與 1。
func walk(p string, a, b any, diff func(string, any, any)) {
	switch x := a.(type) {
	case map[string]any:
		if y, ok := b.(map[string]any); ok {
			keys := maps.Clone(x)
			maps.Copy(keys, y)
			for _, k := range slices.Sorted(maps.Keys(keys)) {
				xv, xok := x[k]
				yv, yok := y[k]
				if !xok {
					diff(p+"/"+escape(k), missing{}, yv)
				} else if !yok {
					diff(p+"/"+escape(k), xv, missing{})
				} else {
					walk(p+"/"+escape(k), xv, yv, diff)
				}
			}
			return
		}
	case []any:
		if y, ok := b.([]any); ok {
			if len(x) != len(y) {
				diff(p, fmt.Sprintf("%d 筆", len(x)), fmt.Sprintf("%d 筆", len(y)))
				return
			}
			for i := range x {
				walk(fmt.Sprintf("%s/%d", p, i), x[i], y[i], diff)
			}
			return
		}
	}
	if fmt.Sprintf("%T%v", a, a) != fmt.Sprintf("%T%v", b, b) {
		diff(p, a, b)
	}
}

func cookies(h http.Header) string {
	var out []string
	for _, line := range h.Values("Set-Cookie") {
		name, rest, _ := strings.Cut(line, "=")
		value, attrs, _ := strings.Cut(rest, ";")
		parts := strings.Split(strings.ToLower(attrs), ";")
		keep := parts[:0]
		for _, a := range parts {
			if a = strings.TrimSpace(a); a != "" && !strings.HasPrefix(a, "expires=") {
				keep = append(keep, a)
			}
		}
		slices.Sort(keep)
		out = append(out, fmt.Sprintf("%s 有值=%v %v", name, value != "", keep))
	}
	slices.Sort(out)
	return strings.Join(out, "; ")
}

func escape(k string) string {
	return strings.ReplaceAll(strings.ReplaceAll(k, "~", "~0"), "/", "~1")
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
