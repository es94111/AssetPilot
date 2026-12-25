package webhooks

import (
	"net/http"
	"regexp"
	"slices"
	"strconv"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

const maxURL = 2048

func insecure(message string) *apitoken.Error {
	return &apitoken.Error{Message: message, Status: http.StatusBadRequest, Code: "InsecureWebhookUrl"}
}

// ValidateURL 對應 validateWebhookUrl：只接受 HTTPS、沒有帳號密碼，也不是本機或內網的網址。
// raw 是 JSON 解析後的值。回傳整理過的網址，結果和 new URL(raw).toString() 相同。錯誤的型別是 *apitoken.Error。
//
// 這裡只看網址文字，不查詢網域。連線前還要用 ResolveTargetAddresses 與 IsBlockedIPAddress
// 檢查每一個位址，再用 PinnedTransport 直接連到檢查過的位址。
func ValidateURL(raw any) (string, error) {
	e, err := validate(raw)
	if err != nil {
		return "", err
	}
	return e.href, nil
}

func validate(raw any) (endpoint, *apitoken.Error) {
	value, _ := raw.(string)
	if value = textx.Trim(value); value == "" {
		return endpoint{}, apitoken.Invalid("必須提供 Webhook 目標網址（url）")
	}
	if textx.Len(value) > maxURL {
		return endpoint{}, apitoken.Invalid("Webhook 目標網址過長")
	}
	e, ok := parseEndpoint(value)
	switch {
	case !ok:
		return endpoint{}, apitoken.Invalid("Webhook 目標網址格式無效")
	case e.scheme != "https":
		return endpoint{}, insecure("Webhook 目標網址必須使用 HTTPS")
	case e.credentials:
		return endpoint{}, insecure("Webhook 目標網址不得包含帳號密碼")
	// 尾端的點也指向同一台主機，不去掉會讓 localhost. 通過檢查。
	case blockedHost(strings.TrimRight(e.hostname, ".")):
		return endpoint{}, insecure("Webhook 目標網址不得指向本機或內部網路")
	}
	return e, nil
}

// IsBlockedIPAddress 對應 isBlockedIpAddress：本機、內網、保留網段，以及把這些位址藏在
// IPv4 對映、NAT64、6to4 裡的 IPv6 都會擋下。看不懂的文字也一律擋下。
func IsBlockedIPAddress(address string) bool {
	value := strings.TrimSuffix(strings.TrimPrefix(strings.ToLower(textx.Trim(address)), "["), "]")
	if value == "" || strings.Contains(value, "%") {
		return true
	}
	if _, ok := ipv4(value); ok {
		return privateIPv4(value)
	}
	if groups, ok := ipv6(value); ok {
		return privateIPv6(groups)
	}
	return true
}

func blockedHost(host string) bool {
	switch host {
	case "", "localhost", "localhost.localdomain", "ip6-localhost", "ip6-loopback", "0.0.0.0", "127.0.0.1", "::1", "::":
		return true
	}
	if strings.HasSuffix(host, ".localhost") || strings.HasSuffix(host, ".local") || privateIPv4(host) {
		return true
	}
	if !strings.Contains(host, ":") {
		return false
	}
	groups, ok := ipv6(host)
	return ok && privateIPv6(groups)
}

// 下面兩個讀法刻意和 Node 一樣寬鬆，不用 netip.ParseAddr：前者會接受 010.0.0.1 這類寫法，
// 兩邊對同一段文字的判斷才會相同。
var (
	ipv4Text = regexp.MustCompile(`^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$`)
	ipv4Tail = regexp.MustCompile(`(?:^|:)(\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3})$`)
	hexGroup = regexp.MustCompile(`^[0-9a-f]{1,4}$`)
)

func ipv4(s string) (uint32, bool) {
	m := ipv4Text.FindStringSubmatch(s)
	if m == nil {
		return 0, false
	}
	var ip uint32
	for _, part := range m[1:] {
		n, err := strconv.ParseUint(part, 10, 8)
		if err != nil {
			return 0, false
		}
		ip = ip<<8 | uint32(n)
	}
	return ip, true
}

var privateRanges = []struct {
	base uint32
	bits int
}{
	{0x00000000, 8}, {0x0a000000, 8}, {0x64400000, 10}, {0x7f000000, 8}, // 本網路、內網、電信商共用、本機
	{0xa9fe0000, 16}, {0xac100000, 12}, // 連結本地（含雲端主機資訊 169.254.169.254）、內網
	{0xc0000000, 24}, {0xc0000200, 24}, {0xc0586300, 24}, {0xc0a80000, 16}, // 協定保留、文件範例、6to4 轉送、內網
	{0xc6120000, 15}, {0xc6336400, 24}, {0xcb007100, 24}, // 效能測試、文件範例
	{0xe0000000, 4}, {0xf0000000, 4}, // 群播、保留
}

func privateIPv4(s string) bool {
	ip, ok := ipv4(s)
	if !ok {
		return false
	}
	for _, r := range privateRanges {
		if ip>>(32-r.bits) == r.base>>(32-r.bits) {
			return true
		}
	}
	return false
}

// ipv6 把文字展開成 8 組數字，對應 parseIpv6。
func ipv6(s string) (groups [8]uint16, ok bool) {
	if m := ipv4Tail.FindStringSubmatch(s); m != nil {
		ip, ok := ipv4(m[1])
		if !ok {
			return groups, false
		}
		s = strings.TrimSuffix(strings.TrimSuffix(s, m[1]), ":")
		if s == "" {
			return [8]uint16{5: 0xffff, 6: uint16(ip >> 16), 7: uint16(ip)}, true
		}
		s += ":" + strconv.FormatUint(uint64(ip>>16), 16) + ":" + strconv.FormatUint(uint64(ip&0xffff), 16)
	}
	head, tail, _ := strings.Cut(s, "::")
	if strings.Contains(tail, "::") || strings.HasPrefix(tail, ":") {
		return groups, false
	}
	var front, back []string
	if head != "" {
		front = strings.Split(head, ":")
	}
	if tail != "" {
		back = strings.Split(tail, ":")
	}
	if len(front)+len(back) > 8 {
		return groups, false
	}
	parts := slices.Concat(front, slices.Repeat([]string{"0"}, 8-len(front)-len(back)), back)
	for i, part := range parts {
		if !hexGroup.MatchString(part) {
			return groups, false
		}
		n, _ := strconv.ParseUint(part, 16, 16)
		groups[i] = uint16(n)
	}
	return groups, true
}

func privateIPv6(g [8]uint16) bool {
	zero := func(part []uint16) bool { return !slices.ContainsFunc(part, func(n uint16) bool { return n != 0 }) }
	if zero(g[:7]) && g[7] <= 1 { // :: 與 ::1
		return true
	}
	// 藏在 IPv6 裡的 IPv4 用 IPv4 的規則判斷，公開位址仍可使用。
	switch {
	case zero(g[:5]) && (g[5] == 0 || g[5] == 0xffff), // ::x.x.x.x、::ffff:x.x.x.x
		zero(g[:4]) && g[4] == 0xffff && g[5] == 0,     // ::ffff:0:x.x.x.x
		g[0] == 0x64 && g[1] == 0xff9b && zero(g[2:6]): // NAT64
		return privateIPv4(dotted(g[6], g[7]))
	case g[0] == 0x2002: // 6to4
		return privateIPv4(dotted(g[1], g[2]))
	}
	switch {
	case g[0]&0xe000 != 0x2000: // 只有 2000::/3 是一般的公開位址
		return true
	case g[0] == 0x2001 && (g[1]&0xff80 == 0 || g[1] == 0x0db8): // 協定保留、文件範例
		return true
	}
	return g[0] == 0x3fff && g[1]&0xf000 == 0 // 文件範例
}

func dotted(hi, lo uint16) string {
	parts := []string{}
	for _, n := range []uint16{hi >> 8, hi & 255, lo >> 8, lo & 255} {
		parts = append(parts, strconv.Itoa(int(n)))
	}
	return strings.Join(parts, ".")
}
