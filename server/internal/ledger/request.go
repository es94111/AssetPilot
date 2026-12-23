package ledger

import (
	"net"
	"net/http"
	"strconv"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

// requestedLedger 取出請求指定的帳本，沒有指定時是空字串。
// 標頭和網址都有指定而且不同時，ok 為 false。
func requestedLedger(r *http.Request) (id string, ok bool) {
	header := jsin.Trim(header(r, "X-Ledger-Id"))
	query := jsin.Trim(queryParam(r.URL.RawQuery, "ledgerId"))
	switch {
	case header == "":
		return query, true
	case query == "" || header == query:
		return header, true
	}
	return "", false
}

// header 對應 request.headers.get(name) || ""。同名標頭重複時 Node 會用逗號接起來，
// 只取第一個的話，會把 Node 找不到的帳本當成有效。
func header(r *http.Request, name string) string {
	return textx.FromLatin1(strings.Join(r.Header.Values(name), ", "))
}

// queryParam 對應 URL.searchParams.get(name) || ""。
//
// 不能用 r.URL.Query()：它會默默丟掉含有分號或錯誤 % 編碼的參數，
// 使用者指定了帳本卻被當成沒有指定，資料就會寫進個人帳本。
func queryParam(raw, name string) string {
	for pair := range strings.SplitSeq(raw, "&") {
		if key, value, _ := strings.Cut(pair, "="); decodeForm(key) == name {
			return decodeForm(value)
		}
	}
	return ""
}

func decodeForm(s string) string {
	out := make([]byte, 0, len(s))
	for i := 0; i < len(s); i++ {
		c := s[i]
		if c == '+' {
			c = ' '
		} else if c == '%' && i+2 < len(s) {
			if n, err := strconv.ParseUint(s[i+1:i+3], 16, 8); err == nil {
				c = byte(n)
				i += 2
			}
		}
		out = append(out, c)
	}
	return strings.ToValidUTF8(string(out), "\ufffd")
}

// requestPath 對應 request.nextUrl.pathname，保留網址編碼。
func requestPath(r *http.Request) string { return r.URL.EscapedPath() }

// forwardedFor 是 X-Forwarded-For 的第一段原文，只給帳本稽核用。
// 使用者可以自己填這個標頭，限流和管理員檢查要用 httpapi.ClientIPFunc。
func forwardedFor(r *http.Request) string {
	if len(r.Header.Values("X-Forwarded-For")) == 0 {
		// Next.js 收到沒有這個標頭的請求時，會自己補上連線位址。
		host, _, _ := net.SplitHostPort(r.RemoteAddr)
		return host
	}
	first, _, _ := strings.Cut(header(r, "X-Forwarded-For"), ",")
	return jsin.Trim(first)
}
