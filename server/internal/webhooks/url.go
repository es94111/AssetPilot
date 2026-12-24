package webhooks

import (
	"fmt"
	"net/netip"
	"net/url"
	"regexp"
	"strconv"
	"strings"
	"unicode"

	"golang.org/x/text/unicode/norm"
)

// endpoint 是照瀏覽器規則（WHATWG URL）整理過的網址。
//
// 不能用標準庫的 url.Parse：它不會把 0x7f.1、１２７.0.0.1 或 LOCALHOST 換成實際連線的主機，
// 檢查時看到的主機就會和 Node 不同。
type endpoint struct {
	scheme      string
	credentials bool   // 有帳號或密碼
	hostname    string // 不含 IPv6 的中括號
	host        string // Host 標頭，443 埠省略
	port        string
	path        string // 路徑與查詢參數
	href        string
}

var schemePattern = regexp.MustCompile(`^([A-Za-z][A-Za-z0-9+.-]*):`)

// defaultPorts 是有固定格式的網址種類。其他種類一定會被拒絕，只需要知道格式對不對。
var defaultPorts = map[string]string{"https": "443", "http": "80", "wss": "443", "ws": "80", "ftp": "21"}

// parseEndpoint 對應 new URL(raw)，格式無效時 ok 是 false。
func parseEndpoint(raw string) (e endpoint, ok bool) {
	raw = strings.TrimFunc(raw, func(r rune) bool { return r <= ' ' })
	raw = strings.NewReplacer("\t", "", "\n", "", "\r", "").Replace(raw)
	m := schemePattern.FindStringSubmatch(raw)
	if m == nil {
		return e, false
	}
	e.scheme = strings.ToLower(m[1])
	rest, fragment, hasFragment := strings.Cut(raw[len(m[0]):], "#")
	port, special := defaultPorts[e.scheme]
	switch {
	case special:
		rest = strings.TrimLeft(rest, `/\`)
	case e.scheme == "file":
		return e, validFile(rest)
	case !strings.HasPrefix(rest, "//"):
		return e, true
	default:
		return e, validOpaque(rest[2:])
	}
	end := strings.IndexAny(rest, `/\?`)
	if end < 0 {
		end = len(rest)
	}
	authority, tail := rest[:end], rest[end:]
	if at := strings.LastIndexByte(authority, '@'); at >= 0 {
		user, password, _ := strings.Cut(authority[:at], ":")
		e.credentials, authority = user != "" || password != "", authority[at+1:]
	}
	host, explicit, ok := splitPort(authority)
	if !ok {
		return e, false
	}
	if e.hostname, ok = parseHost(host); !ok {
		return e, false
	}
	e.host, e.port = e.hostname, port
	if strings.Contains(e.hostname, ":") {
		e.host = "[" + e.hostname + "]"
	}
	if explicit != "" && explicit != port {
		e.port = explicit
		e.host += ":" + explicit
	}
	path, query, hasQuery := strings.Cut(tail, "?")
	e.path = normalizePath(path)
	e.href = e.scheme + "://" + e.host + e.path
	if hasQuery {
		query = percentEncode(query, " \"#<>'")
		e.href += "?" + query
		if query != "" { // 只有問號時 url.search 是空字串
			e.path += "?" + query
		}
	}
	if hasFragment {
		e.href += "#" + percentEncode(fragment, " \"<>`")
	}
	return e, true
}

// splitPort 分開主機與埠號，中括號裡的冒號屬於 IPv6。
func splitPort(authority string) (host, port string, ok bool) {
	inside, colon := false, -1
	for i := range len(authority) {
		switch c := authority[i]; {
		case c == '[':
			inside = true
		case c == ']':
			inside = false
		case c == ':' && !inside && colon < 0:
			colon = i
		}
	}
	if colon < 0 {
		return authority, "", true
	}
	host, port = authority[:colon], authority[colon+1:]
	if port == "" {
		return host, "", true
	}
	if !digits(port) {
		return "", "", false
	}
	n, err := strconv.ParseUint(port, 10, 16)
	return host, strconv.FormatUint(n, 10), err == nil
}

func digits(s string) bool {
	return s != "" && strings.Trim(s, "0123456789") == ""
}

// parseHost 對應 WHATWG 的 host parser，回傳小寫的網域、標準寫法的 IPv4 或不含中括號的 IPv6。
func parseHost(host string) (string, bool) {
	if strings.HasPrefix(host, "[") {
		if !strings.HasSuffix(host, "]") {
			return "", false
		}
		addr, err := netip.ParseAddr(host[1 : len(host)-1])
		if err != nil || !addr.Is6() || addr.Zone() != "" {
			return "", false
		}
		return formatIPv6(addr), true
	}
	domain, ok := domainToASCII(percentDecode(host))
	if !ok || domain == "" || strings.ContainsFunc(domain, forbiddenInDomain) {
		return "", false
	}
	if endsInNumber(domain) {
		return parseIPv4(domain)
	}
	return domain, true
}

func forbiddenInDomain(r rune) bool {
	return r <= ' ' || r == 0x7f || strings.ContainsRune(`#/:<>?@[\]^|%`, r)
}

func percentDecode(s string) string {
	if !strings.Contains(s, "%") {
		return s
	}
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
	return b.String()
}

// ignored 是國際網域名稱會直接刪掉的看不見的字元。
var ignored = &unicode.RangeTable{R16: []unicode.Range16{
	{Lo: 0x00ad, Hi: 0x00ad, Stride: 1}, {Lo: 0x034f, Hi: 0x034f, Stride: 1}, {Lo: 0x180b, Hi: 0x180d, Stride: 1},
	{Lo: 0x200b, Hi: 0x200b, Stride: 1}, {Lo: 0x2060, Hi: 0x2060, Stride: 1}, {Lo: 0xfe00, Hi: 0xfe0f, Stride: 1}, {Lo: 0xfeff, Hi: 0xfeff, Stride: 1},
}}

// domainToASCII 對應網域的 ToASCII（UTS 46）：全形、大小寫換成標準寫法，非英文的部分轉成 Punycode。
//
// 沒有整張 UTS 46 對照表，用 NFKC 與小寫轉換代替，常見的網域結果相同。即使有少數字元不同，
// 也只會連到另一個公開網址，因為連線前還會檢查實際的 IP。
func domainToASCII(s string) (string, bool) {
	if !strings.ContainsFunc(s, func(r rune) bool { return r > unicode.MaxASCII }) {
		return strings.ToLower(s), true
	}
	s = strings.Map(func(r rune) rune {
		if unicode.Is(ignored, r) {
			return -1
		}
		return unicode.ToLower(r)
	}, s)
	s = norm.NFC.String(strings.ToLower(norm.NFKC.String(s)))
	labels := strings.Split(strings.ReplaceAll(s, "\u3002", "."), ".")
	for i, label := range labels {
		if !strings.ContainsFunc(label, func(r rune) bool { return r > unicode.MaxASCII }) {
			continue
		}
		for j, r := range label {
			if r == unicode.ReplacementChar || !unicode.IsGraphic(r) || j == 0 && unicode.IsMark(r) {
				return "", false
			}
		}
		labels[i] = "xn--" + punycode([]rune(label))
	}
	return strings.Join(labels, "."), true
}

// punycode 是 RFC 3492 的編碼。
func punycode(label []rune) string {
	const base, tMin, tMax, skew, damp = 36, 1, 26, 38, 700
	var out []byte
	for _, r := range label {
		if r <= unicode.MaxASCII {
			out = append(out, byte(r))
		}
	}
	basic := len(out)
	done := basic
	if basic > 0 {
		out = append(out, '-')
	}
	n, delta, bias := rune(128), 0, 72
	for done < len(label) {
		next := rune(unicode.MaxRune)
		for _, r := range label {
			if r >= n && r < next {
				next = r
			}
		}
		delta += int(next-n) * (done + 1)
		n = next
		for _, r := range label {
			if r < n {
				delta++
			}
			if r != n {
				continue
			}
			q := delta
			for k := base; ; k += base {
				t := min(max(k-bias, tMin), tMax)
				if q < t {
					break
				}
				out = append(out, "abcdefghijklmnopqrstuvwxyz0123456789"[t+(q-t)%(base-t)])
				q = (q - t) / (base - t)
			}
			out = append(out, "abcdefghijklmnopqrstuvwxyz0123456789"[q])
			if done == basic {
				delta /= damp
			} else {
				delta /= 2
			}
			done++
			delta += delta / done
			for bias = 0; delta > (base-tMin)*tMax/2; bias += base {
				delta /= base - tMin
			}
			bias += (base - tMin + 1) * delta / (delta + skew)
			delta = 0
		}
		delta++
		n++
	}
	return string(out)
}

// endsInNumber 判斷主機要不要當成 IPv4，例如 127.1 與 0x7f.1。
func endsInNumber(host string) bool {
	parts := strings.Split(host, ".")
	last := parts[len(parts)-1]
	if last == "" && len(parts) > 1 {
		last = parts[len(parts)-2]
	}
	_, ok := parseIPv4Number(last)
	return ok || digits(last)
}

func parseIPv4Number(s string) (uint64, bool) {
	base := 10
	switch {
	case s == "":
		return 0, false
	case strings.HasPrefix(s, "0x"):
		s, base = s[2:], 16
	case len(s) > 1 && s[0] == '0':
		s, base = s[1:], 8
	}
	if s == "" {
		return 0, true // 0x 等於 0
	}
	if strings.ContainsAny(s, "+-_") {
		return 0, false
	}
	n, err := strconv.ParseUint(s, base, 64)
	return n, err == nil
}

func parseIPv4(host string) (string, bool) {
	parts := strings.Split(host, ".")
	if len(parts) > 1 && parts[len(parts)-1] == "" {
		parts = parts[:len(parts)-1]
	}
	if len(parts) > 4 {
		return "", false
	}
	var ip uint64
	for i, part := range parts {
		n, ok := parseIPv4Number(part)
		if !ok {
			return "", false
		}
		if i < len(parts)-1 {
			if n > 255 {
				return "", false
			}
			ip |= n << (8 * (3 - i))
			continue
		}
		if n >= 1<<(8*(5-len(parts))) {
			return "", false
		}
		ip |= n
	}
	return fmt.Sprintf("%d.%d.%d.%d", ip>>24&255, ip>>16&255, ip>>8&255, ip&255), true
}

// formatIPv6 和 netip 的差別是 IPv4 對映位址也用十六進位，與瀏覽器相同。
func formatIPv6(addr netip.Addr) string {
	b := addr.As16()
	var groups [8]string
	for i := range groups {
		groups[i] = strconv.FormatUint(uint64(b[2*i])<<8|uint64(b[2*i+1]), 16)
	}
	start, length := 0, 1 // 只縮短連續兩組以上的 0，一樣長時取第一段
	for i := 0; i < 8; i++ {
		n := 0
		for i+n < 8 && groups[i+n] == "0" {
			n++
		}
		if n > length {
			start, length = i, n
		}
		i += n
	}
	if length == 1 {
		return strings.Join(groups[:], ":")
	}
	return strings.Join(groups[:start], ":") + "::" + strings.Join(groups[start+length:], ":")
}

// normalizePath 解開 . 與 ..（含 %2e 寫法），反斜線當成斜線。
func normalizePath(path string) string {
	path = strings.TrimPrefix(strings.ReplaceAll(path, `\`, "/"), "/")
	segments := strings.Split(path, "/")
	var out []string
	for i, s := range segments {
		switch strings.ReplaceAll(strings.ToLower(s), "%2e", ".") {
		case "..":
			out = out[:max(0, len(out)-1)]
		case ".":
		default:
			out = append(out, percentEncode(s, " \"#<>?`{}^"))
			continue
		}
		if i == len(segments)-1 {
			out = append(out, "")
		}
	}
	return "/" + strings.Join(out, "/")
}

// percentEncode 跳脫控制字元、非 ASCII 字元與 chars。已經是 %XX 的內容原樣保留。
func percentEncode(s, chars string) string {
	s = strings.ToValidUTF8(s, "\ufffd")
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

// validFile 與 validOpaque 只判斷其他種類的網址格式是否正確，決定要回報哪一種錯誤。
func validFile(rest string) bool {
	rest = strings.ReplaceAll(rest, `\`, "/")
	if !strings.HasPrefix(rest, "//") {
		return true
	}
	host := rest[2:]
	if end := strings.IndexAny(host, "/?"); end >= 0 {
		host = host[:end]
	}
	if host == "" || len(host) == 2 && (host[1] == ':' || host[1] == '|') && unicode.IsLetter(rune(host[0])) { // 磁碟機代號
		return true
	}
	_, ok := parseHost(host)
	return ok
}

func validOpaque(rest string) bool {
	if end := strings.IndexAny(rest, "/?"); end >= 0 {
		rest = rest[:end]
	}
	at := strings.LastIndexByte(rest, '@')
	host, _, ok := splitPort(rest[at+1:])
	switch {
	case !ok:
		return false
	case host == "":
		return rest == "" // 有帳號或埠號就一定要有主機
	case strings.HasPrefix(host, "["):
		_, ok = parseHost(host)
		return ok
	}
	return !strings.ContainsAny(host, "\x00\t\n\r #/:<>?@[\\]^|")
}
