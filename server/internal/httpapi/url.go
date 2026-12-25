package httpapi

import (
	"fmt"
	"net/http"
	"net/url"
	"regexp"
	"strings"
	"unicode/utf8"
)

// target 是照 Next.js 的規則整理過的請求網址。path 保留 %XX 原樣，
// 因為 proxy.ts 和路由比對的都是還沒解碼的文字：/api/%68ealth 不是 /api/health。
type target struct{ path, query, hash string }

// parseTarget 對應 new URL(req.url)：解開 . 與 ..（含 %2e 寫法），再補上必要的跳脫。
func parseTarget(uri string) target {
	var t target
	uri, t.hash, _ = strings.Cut(uri, "#")
	uri, t.query, _ = strings.Cut(uri, "?")
	var out []string
	segments := strings.Split(strings.TrimPrefix(uri, "/"), "/")
	for i, s := range segments {
		last := i == len(segments)-1
		switch strings.ReplaceAll(strings.ToLower(s), "%2e", ".") {
		case ".":
		case "..":
			out = out[:max(0, len(out)-1)]
		default:
			out = append(out, escapeOnly(s, "\"<>^`{}"))
			continue
		}
		if last {
			out = append(out, "")
		}
	}
	t.path = "/" + strings.Join(out, "/")
	t.query = escapeOnly(t.query, `"<>'`)
	return t
}

func escapeOnly(s, chars string) string {
	if !strings.ContainsAny(s, chars) {
		return s
	}
	var b strings.Builder
	for i := range len(s) {
		if strings.IndexByte(chars, s[i]) >= 0 {
			fmt.Fprintf(&b, "%%%02X", s[i])
		} else {
			b.WriteByte(s[i])
		}
	}
	return b.String()
}

var repeatedSlashes = regexp.MustCompile(`[/\\]+`)

// cleanURL 整理網址，在所有檢查之前執行，後面的檢查與路由才會看到同一個路徑。
//
// 雙斜線、反斜線和結尾斜線都用 308 轉到整理後的網址，與 Next.js 相同。
// 標準庫的 ServeMux 也會自動轉址，但狀態碼和規則不同，所以不能留給它處理。
func cleanURL(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		uri := r.RequestURI
		if !strings.HasPrefix(uri, "/") || !ascii(uri) {
			w.WriteHeader(http.StatusBadRequest)
			return
		}
		path, query, hasQuery := strings.Cut(uri, "?")
		if strings.Contains(path, "//") || strings.Contains(path, `\`) {
			path = repeatedSlashes.ReplaceAllString(path, "/")
			if hasQuery {
				path += "?" + query
			}
			t := parseTarget(path)
			location := t.path
			if t.query != "" {
				location += "?" + t.query
			}
			if t.hash != "" {
				location += "#" + t.hash
			}
			reject(w, r, permanent(location))
			return
		}
		t := parseTarget(uri)
		if t.path != "/" && strings.HasSuffix(t.path, "/") {
			location := strings.TrimSuffix(t.path, "/")
			if q := parseQuery(t.query).encode(componentEscape); q != "" {
				location += "?" + q
			}
			reject(w, r, permanent(location))
			return
		}
		decoded, err := url.PathUnescape(t.path)
		if err != nil {
			w.WriteHeader(http.StatusBadRequest)
			return
		}
		// 瀏覽器規格不編碼 |，但標準庫認為它不合法，會改用解碼後的路徑重新編碼。
		raw := strings.ReplaceAll(t.path, "|", "%7C")
		clean := *r
		clean.URL = &url.URL{Path: decoded, RawPath: raw, RawQuery: t.query}
		if clean.URL.EscapedPath() != raw {
			w.WriteHeader(http.StatusBadRequest) // 後面的檢查和路由必須看到同一個路徑
			return
		}
		next.ServeHTTP(w, &clean)
	})
}

func ascii(s string) bool {
	for i := range len(s) {
		if s[i] >= utf8.RuneSelf {
			return false
		}
	}
	return true
}

// permanent 不會轉到外站：location 的路徑一定以單一斜線開頭。
func permanent(location string) *Response {
	resp := redirect(http.StatusPermanentRedirect, location)
	resp.Header.Set("Refresh", "0;url="+location)
	return resp
}

// redirect 的本文是目的網址，沒有 Content-Type，與 Next.js 相同。
func redirect(status int, location string) *Response {
	resp := &Response{Status: status, Header: http.Header{
		"Location": {location}, "Content-Type": nil, // nil 可避免標準庫自動猜測
	}, Body: []byte(location)}
	if strings.ContainsAny(location, "?#") {
		// 轉址標頭和本文都可能含有邀請碼或 OAuth 憑證。
		resp.Header.Set("Cache-Control", "private, no-store")
	}
	return resp
}

// queryValues 保留欄位第一次出現的順序。同名的值放在一起，和 Next.js 相同。
type queryValues struct {
	names  []string
	values map[string][]string
}

func parseQuery(raw string) queryValues {
	q := queryValues{values: map[string][]string{}}
	for pair := range strings.SplitSeq(raw, "&") {
		if pair == "" {
			continue
		}
		name, value, _ := strings.Cut(pair, "=")
		name, value = formUnescape(name), formUnescape(value)
		if _, seen := q.values[name]; !seen {
			q.names = append(q.names, name)
		}
		q.values[name] = append(q.values[name], value)
	}
	return q
}

func (q queryValues) encode(escape func(string) string) string {
	var pairs []string
	for _, name := range q.names {
		for _, value := range q.values[name] {
			pairs = append(pairs, escape(name)+"="+escape(value))
		}
	}
	return strings.Join(pairs, "&")
}

// formUnescape 對應 URLSearchParams：寫錯的 %XX 原樣保留，不當成錯誤。
func formUnescape(s string) string {
	b := make([]byte, 0, len(s))
	for i := 0; i < len(s); i++ {
		if s[i] == '+' {
			b = append(b, ' ')
			continue
		}
		if s[i] == '%' && i+2 < len(s) {
			if c, err := url.PathUnescape(s[i : i+3]); err == nil {
				b = append(b, c...)
				i += 2
				continue
			}
		}
		b = append(b, s[i])
	}
	return strings.ToValidUTF8(string(b), "\uFFFD")
}

// formEscape 對應 URLSearchParams.toString()。
func formEscape(s string) string {
	return strings.NewReplacer("~", "%7E", "%2A", "*").Replace(url.QueryEscape(s))
}

// componentEscape 對應 encodeURIComponent。
func componentEscape(s string) string {
	return strings.NewReplacer("+", "%20", "%21", "!", "%27", "'", "%28", "(", "%29", ")", "%2A", "*").Replace(url.QueryEscape(s))
}
