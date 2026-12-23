package mcpauth

import (
	"fmt"
	"math/big"
	"net/netip"
	"net/url"
	"regexp"
	"strconv"
	"strings"
	"unicode/utf8"
)

// webURL 對應 JavaScript 的 new URL(value)。
//
// 不用標準庫的 url.Parse：它不會把 http://2130706433/ 認成 127.0.0.1，也不化簡 %2e%2e，
// 兩邊對主機名稱的看法不同，就可能放行不該放行的返回網址。
// 主機名稱含中文等非 ASCII 字元時視為無法解析，請改填 xn-- 開頭的寫法。
type webURL struct {
	scheme      string // 沒有冒號
	credentials bool   // 帶有帳號或密碼
	host        string // hostname，IPv6 含中括號
	port        string // 預設的連接埠是空字串
	path        string
	query       string // 沒有問號
	hasQuery    bool
	fragment    string
	hasFragment bool
}

var (
	urlScheme     = regexp.MustCompile(`^([A-Za-z][A-Za-z0-9+.\-]*):`)
	forbiddenHost = regexp.MustCompile(`[\x00-\x20"#/:<>?@\[\\\]^|%\x7f]`)
	defaultPorts  = map[string]string{"http": "80", "https": "443", "ws": "80", "wss": "443", "ftp": "21"}
	numericLabel  = regexp.MustCompile(`^(?:[0-9]+|0[xX][0-9A-Fa-f]*)$`)
)

func parseURL(raw string) (*webURL, bool) {
	raw = strings.TrimFunc(raw, func(r rune) bool { return r <= ' ' })
	raw = strings.NewReplacer("\t", "", "\n", "", "\r", "").Replace(raw)
	m := urlScheme.FindStringSubmatch(raw)
	if m == nil {
		return nil, false
	}
	u := &webURL{scheme: strings.ToLower(m[1])}
	rest := raw[len(m[0]):]
	rest, u.fragment, u.hasFragment = strings.Cut(rest, "#")
	rest, u.query, u.hasQuery = strings.Cut(rest, "?")
	standard, special := defaultPorts[u.scheme]
	if !special {
		return u, u.parseOther(rest)
	}
	u.query = percentEncode(u.query, ` "#<>'`)
	rest = strings.TrimLeft(strings.ReplaceAll(rest, `\`, "/"), "/")
	authority, path, _ := strings.Cut(rest, "/")
	if at := strings.LastIndexByte(authority, '@'); at >= 0 {
		u.credentials = strings.Trim(authority[:at], ":") != "" || strings.Count(authority[:at], ":") > 1
		authority = authority[at+1:]
	}
	host, port, ok := splitPort(authority)
	if !ok || host == "" {
		return nil, false
	}
	if port != standard {
		u.port = port
	}
	if u.host, ok = parseHost(host); !ok {
		return nil, false
	}
	u.path = normalizePath(path)
	return u, true
}

// parseOther 處理 http 家族以外的網址。這些網址後面一定會被拒絕，
// 這裡只分辨「不是網址」與「不是 HTTPS」，兩者的錯誤文字不同。
func (u *webURL) parseOther(rest string) bool {
	authority, found := strings.CutPrefix(rest, "//")
	if !found || u.scheme == "file" {
		return true
	}
	authority, u.path, _ = strings.Cut(authority, "/")
	bare := !strings.ContainsAny(authority, "@:") // 沒有主機名稱時也不能有帳號或連接埠
	if at := strings.LastIndexByte(authority, '@'); at >= 0 {
		authority = authority[at+1:]
	}
	host, _, ok := splitPort(authority)
	if strings.HasPrefix(host, "[") {
		_, valid := parseHost(host)
		return ok && valid
	}
	return ok && !strings.ContainsAny(host, "\x00 #/:<>?@[\\]^|") && (host != "" || bare)
}

func splitPort(authority string) (host, port string, ok bool) {
	colon := strings.LastIndexByte(authority, ':')
	if colon < 0 || colon < strings.LastIndexByte(authority, ']') {
		return authority, "", true
	}
	host, port = authority[:colon], authority[colon+1:]
	if port == "" {
		return host, "", true
	}
	for i := range len(port) {
		if port[i] < '0' || port[i] > '9' {
			return "", "", false
		}
	}
	if port = strings.TrimLeft(port, "0"); port == "" {
		port = "0"
	}
	n, err := strconv.ParseUint(port, 10, 16)
	return host, strconv.FormatUint(n, 10), err == nil
}

func parseHost(raw string) (string, bool) {
	if inner, found := strings.CutPrefix(raw, "["); found {
		inner, closed := strings.CutSuffix(inner, "]")
		addr, err := netip.ParseAddr(inner)
		if !closed || err != nil || !addr.Is6() || addr.Zone() != "" {
			return "", false
		}
		if addr.Is4In6() { // 標準庫寫成 ::ffff:1.2.3.4，瀏覽器寫成十六進位
			b := addr.As16()
			return fmt.Sprintf("[::ffff:%x:%x]", uint16(b[12])<<8|uint16(b[13]), uint16(b[14])<<8|uint16(b[15])), true
		}
		return "[" + addr.String() + "]", true
	}
	host := strings.ToLower(percentDecode(raw))
	if !isASCII(host) || forbiddenHost.MatchString(host) {
		return "", false
	}
	labels := strings.Split(strings.TrimSuffix(host, "."), ".")
	if !numericLabel.MatchString(labels[len(labels)-1]) {
		return host, true
	}
	return parseIPv4(labels)
}

// parseIPv4 接受瀏覽器認得的各種寫法：127.1、0x7f.1、017700000001、2130706433。
func parseIPv4(labels []string) (string, bool) {
	if len(labels) > 4 {
		return "", false
	}
	var address uint64
	for i, label := range labels {
		n, ok := parseIPv4Number(label)
		if !ok {
			return "", false
		}
		limit := uint64(256)
		if i == len(labels)-1 {
			limit = 1 << (8 * (5 - len(labels)))
			address += n
		} else {
			address += n << (8 * (3 - i))
		}
		if n >= limit {
			return "", false
		}
	}
	return netip.AddrFrom4([4]byte{byte(address >> 24), byte(address >> 16), byte(address >> 8), byte(address)}).String(), true
}

func parseIPv4Number(s string) (uint64, bool) {
	base := 10
	switch {
	case s == "":
		return 0, false
	case strings.HasPrefix(s, "0x") || strings.HasPrefix(s, "0X"):
		s, base = s[2:], 16
	case len(s) > 1 && s[0] == '0':
		s, base = s[1:], 8
	}
	if s == "" {
		return 0, true
	}
	n, ok := new(big.Int).SetString(s, base)
	if !ok || strings.ContainsAny(s, "+-_") {
		return 0, false
	}
	if !n.IsUint64() || n.Uint64() > 1<<32 {
		return 1 << 32, true // 太大，由呼叫端拒絕
	}
	return n.Uint64(), true
}

func normalizePath(raw string) string {
	var out []string
	segments := strings.Split(raw, "/")
	for i, s := range segments {
		last := i == len(segments)-1
		switch strings.ReplaceAll(strings.ToLower(s), "%2e", ".") {
		case ".":
		case "..":
			out = out[:max(0, len(out)-1)]
		default:
			out = append(out, percentEncode(s, " \"#<>?^`{}"))
			continue
		}
		if last {
			out = append(out, "")
		}
	}
	return "/" + strings.Join(out, "/")
}

// percentEncode 跳脫控制字元、非 ASCII 字元與 chars 列出的字元，已有的 %XX 原樣保留。
func percentEncode(s, chars string) string {
	var b strings.Builder
	for i := range len(s) {
		if c := s[i]; c < ' ' || c > '~' || strings.IndexByte(chars, c) >= 0 {
			fmt.Fprintf(&b, "%%%02X", c)
		} else {
			b.WriteByte(c)
		}
	}
	return b.String()
}

// percentDecode 解開 %XX，寫錯的原樣保留。
func percentDecode(s string) string {
	b := make([]byte, 0, len(s))
	for i := 0; i < len(s); i++ {
		if s[i] == '%' && i+2 < len(s) {
			if n, err := strconv.ParseUint(s[i+1:i+3], 16, 8); err == nil && s[i+1] != '+' && s[i+1] != '-' {
				b = append(b, byte(n))
				i += 2
				continue
			}
		}
		b = append(b, s[i])
	}
	return string(b)
}

func isASCII(s string) bool {
	return strings.IndexFunc(s, func(r rune) bool { return r >= utf8.RuneSelf }) < 0
}

// hostPort 對應 url.host。
func (u *webURL) hostPort() string {
	if u.port == "" {
		return u.host
	}
	return u.host + ":" + u.port
}

// origin 對應 url.origin，http 家族以外是 "null"。
func (u *webURL) origin() string {
	if _, special := defaultPorts[u.scheme]; !special {
		return "null"
	}
	return u.scheme + "://" + u.hostPort()
}

// search 對應 url.search，只有問號時是空字串。
func (u *webURL) search() string {
	if u.query == "" {
		return ""
	}
	return "?" + u.query
}

// href 只用在沒有帳號密碼的 http 與 https 網址。
func (u *webURL) href() string {
	s := u.origin() + u.path
	if u.hasQuery {
		s += "?" + u.query
	}
	if u.hasFragment {
		s += "#" + percentEncode(u.fragment, " \"<>`")
	}
	return s
}

type param struct{ name, value string }

// setParam 對應 url.searchParams.set：蓋掉第一個同名欄位，刪除其餘的。
// 和瀏覽器一樣，整個查詢字串都會重新編碼。
func (u *webURL) setParam(name, value string) {
	params, found := parseForm(u.query), false
	kept := params[:0]
	for _, p := range params {
		if p.name == name {
			if found {
				continue
			}
			p.value, found = value, true
		}
		kept = append(kept, p)
	}
	if !found {
		kept = append(kept, param{name, value})
	}
	pairs := make([]string, len(kept))
	for i, p := range kept {
		pairs[i] = formEscape(p.name) + "=" + formEscape(p.value)
	}
	u.query, u.hasQuery = strings.Join(pairs, "&"), true
}

// parseForm 對應 application/x-www-form-urlencoded 的解析，保留順序與重複的欄位。
func parseForm(raw string) []param {
	var out []param
	for pair := range strings.SplitSeq(raw, "&") {
		if pair == "" {
			continue
		}
		name, value, _ := strings.Cut(pair, "=")
		out = append(out, param{formUnescape(name), formUnescape(value)})
	}
	return out
}

func formUnescape(s string) string {
	return strings.ToValidUTF8(percentDecode(strings.ReplaceAll(s, "+", " ")), "\uFFFD")
}

func formEscape(s string) string {
	return strings.NewReplacer("~", "%7E", "%2A", "*").Replace(url.QueryEscape(s))
}
