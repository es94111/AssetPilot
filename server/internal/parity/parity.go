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
	"regexp"
	"slices"
	"strings"
	"time"
)

type Case struct {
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
	Inputs map[string]string // 測試環境提供的變數，不從回應中取代
	Base   string
	HTTP   *http.Client
	vars   map[string]string // Node 與 Go 產生的 ID 不同，各自記住
}

var compared = []string{"Content-Type", "Location", "Retry-After", "Cache-Control", "Content-Disposition", "Www-Authenticate", "Access-Control-Allow-Origin"}

type result struct {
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
	req, err := http.NewRequest(c.Method, s.Base+fill(c.Path), strings.NewReader(fill(string(c.Body))))
	if err != nil {
		return result{}, fmt.Errorf("%s：請求格式錯誤", c.Name)
	}
	if len(c.Body) > 0 {
		req.Header.Set("Content-Type", "application/json")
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
	if c.ExpectStatus != 0 && res.StatusCode != c.ExpectStatus {
		return result{}, fmt.Errorf("%s：預期 %d，收到 %d", c.Name, c.ExpectStatus, res.StatusCode)
	}
	if len(c.Ignore) > 0 {
		var obj any
		if json.Unmarshal(b, &obj) != nil {
			return result{}, fmt.Errorf("%s：無法檢查時間格式", c.Name)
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
		if json.Unmarshal(b, &v) != nil {
			return result{}, fmt.Errorf("%s：回應不是 JSON，無法取出 %s", c.Name, ptr)
		}
		got, ok := lookup(v, ptr)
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
	return result{res.StatusCode, res.Header, b}, nil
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
					diff(p+"/"+k, missing{}, yv)
				} else if !yok {
					diff(p+"/"+k, xv, missing{})
				} else {
					walk(p+"/"+k, xv, yv, diff)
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

func lookup(v any, ptr string) (any, bool) {
	for _, k := range strings.Split(strings.TrimPrefix(ptr, "/"), "/") {
		m, ok := v.(map[string]any)
		if !ok {
			return nil, false
		}
		if v, ok = m[k]; !ok {
			return nil, false
		}
	}
	return v, true
}
