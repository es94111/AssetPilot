package objectstore

import (
	"context"
	"errors"
	"net"
	"net/netip"
	"net/url"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"time"
)

// endpointError 是端點不安全或寫錯，文字和 assertSafeS3Endpoint 相同，可以直接顯示。
type endpointError string

func (e endpointError) Error() string { return string(e) }

const (
	errFormat     endpointError = "S3 endpoint 網址格式錯誤"
	errNotHTTPS   endpointError = "S3 endpoint 必須使用 HTTPS"
	errInternalIP endpointError = "S3 endpoint 不可指向內部或保留位址"
	errUnresolved endpointError = "S3 endpoint 主機名稱無法解析"
	errResolvedIP endpointError = "S3 endpoint 解析為內部或保留位址，已拒絕"
)

var (
	schemePart    = regexp.MustCompile(`^([a-zA-Z][a-zA-Z0-9+.-]*):`)
	forbiddenHost = regexp.MustCompile(`[\x00-\x20#%/:<>?@\[\\\]^|\x7f-\x{10ffff}]`)
	hexNumber     = regexp.MustCompile(`^0[xX][0-9a-fA-F]*$`)
	digits        = regexp.MustCompile(`^[0-9]+$`)
)

// parseEndpoint 對應 new URL()，只取主機與連接埠，並檢查通訊協定。
//
// 標準庫不把 0x7f.1 或 2130706433 當成 IP，要先照瀏覽器的規則換算，
// 否則看到的主機和 Node 不同。主機名稱含中文時視為格式錯誤，請填 xn-- 開頭的寫法。
func parseEndpoint(raw string) (host, port string, err error) {
	raw = strings.TrimFunc(raw, func(r rune) bool { return r <= ' ' })
	raw = strings.NewReplacer("\t", "", "\n", "", "\r", "").Replace(raw)
	m := schemePart.FindStringSubmatch(raw)
	if m == nil {
		return "", "", errFormat
	}
	scheme := strings.ToLower(m[1])
	if !slices.Contains([]string{"https", "http", "ftp", "ws", "wss"}, scheme) {
		return "", "", errNotHTTPS
	}
	authority := strings.TrimLeft(raw[len(m[0]):], `/\`)
	if i := strings.IndexAny(authority, `/\?#`); i >= 0 {
		authority = authority[:i]
	}
	authority = authority[strings.LastIndexByte(authority, '@')+1:]
	host = authority
	if i := strings.LastIndexByte(authority, ':'); i > strings.LastIndexByte(authority, ']') {
		host, port = authority[:i], authority[i+1:]
	}
	if host, err = parseHost(host); err != nil {
		return "", "", err
	}
	if port != "" {
		n, err := strconv.ParseUint(port, 10, 16)
		if err != nil || !digits.MatchString(port) {
			return "", "", errFormat
		}
		port = strconv.FormatUint(n, 10)
	}
	if scheme != "https" {
		return "", "", errNotHTTPS
	}
	if port == "443" {
		port = ""
	}
	return host, port, nil
}

func parseHost(host string) (string, error) {
	if v6, ok := strings.CutPrefix(host, "["); ok {
		v6, ok = strings.CutSuffix(v6, "]")
		addr, err := netip.ParseAddr(v6)
		if !ok || err != nil || !addr.Is6() || addr.Zone() != "" {
			return "", errFormat
		}
		return addr.String(), nil
	}
	host, err := url.PathUnescape(host)
	if err != nil || host == "" || forbiddenHost.MatchString(host) {
		return "", errFormat
	}
	host = strings.ToLower(host)
	labels := strings.Split(strings.TrimSuffix(host, "."), ".")
	last := labels[len(labels)-1]
	if !digits.MatchString(last) && !hexNumber.MatchString(last) {
		return host, nil
	}
	if len(labels) > 4 {
		return "", errFormat
	}
	var ip uint64
	for i, label := range labels {
		n, err := parseIPv4Number(label)
		limit := uint64(255)
		if i == len(labels)-1 {
			limit = 1<<(8*(5-len(labels))) - 1
		}
		if err != nil || n > limit {
			return "", errFormat
		}
		if i == len(labels)-1 {
			ip += n
		} else {
			ip += n << (8 * (3 - i))
		}
	}
	return netip.AddrFrom4([4]byte{byte(ip >> 24), byte(ip >> 16), byte(ip >> 8), byte(ip)}).String(), nil
}

func parseIPv4Number(label string) (uint64, error) {
	switch {
	case hexNumber.MatchString(label):
		if len(label) == 2 {
			return 0, nil
		}
		return strconv.ParseUint(label[2:], 16, 64)
	case len(label) > 1 && label[0] == '0':
		return strconv.ParseUint(label, 8, 64)
	}
	return strconv.ParseUint(label, 10, 64)
}

var internalRanges = func() (out []netip.Prefix) {
	for _, cidr := range []string{
		"0.0.0.0/8", "10.0.0.0/8", "127.0.0.0/8", "169.254.0.0/16", "172.16.0.0/12", "192.168.0.0/16",
		"100.64.0.0/10", // 電信業者內部
		"192.0.0.0/24",  // IETF 保留
		"198.18.0.0/15", // 效能測試
		"224.0.0.0/3",   // 群播、保留與廣播
		"::/128", "::1/128", "fe80::/10", "fc00::/7", "ff00::/8",
		"64:ff9b::/32", "2002::/16", // NAT64 與 6to4，可以繞回內部的 IPv4
	} {
		out = append(out, netip.MustParsePrefix(cidr))
	}
	return out
}()

// internal 對應 isDisallowedIp。這裡包含雲端主機的 169.254.169.254。
func internal(ip netip.Addr) bool {
	ip = ip.Unmap().WithZone("")
	return !ip.IsValid() || slices.ContainsFunc(internalRanges, func(p netip.Prefix) bool { return p.Contains(ip) })
}

// literal 檢查網址裡直接寫的 IP。是一般網域時 ok 為 false。
func literal(host string) (ip netip.Addr, ok bool, err error) {
	ip, err = netip.ParseAddr(host)
	if err != nil {
		return ip, false, nil
	}
	// 寫在網址裡的 ::ffff:x.x.x.x 沒有正當用途，Node 也一律拒絕。
	if ip.Is4In6() || internal(ip) {
		return ip, true, errInternalIP
	}
	return ip, true, nil
}

// resolve 查出主機的所有位址，只要有一個是內部位址就拒絕。
func (c *Client) resolve(ctx context.Context, host string) ([]netip.Addr, error) {
	if ip, ok, err := literal(host); ok || err != nil {
		return []netip.Addr{ip}, err
	}
	ips, err := c.lookup(ctx, host)
	if err != nil {
		if ctx.Err() != nil {
			return nil, ctx.Err()
		}
		return nil, errUnresolved
	}
	if len(ips) == 0 || slices.ContainsFunc(ips, internal) {
		return nil, errResolvedIP
	}
	return ips, nil
}

// dialSafe 直接連到剛檢查過的位址，不讓系統再查一次網域，避免兩次查詢之間被換成內部位址。
func (c *Client) dialSafe(ctx context.Context, network, address string) (net.Conn, error) {
	host, port, err := net.SplitHostPort(address)
	if err != nil {
		return nil, err
	}
	ips, err := c.resolve(ctx, host)
	if err != nil {
		return nil, err
	}
	// 沒有 IPv6 的主機連 IPv6 位址會等到逾時，所以先試 IPv4。
	slices.SortStableFunc(ips, func(a, b netip.Addr) int { return a.Unmap().BitLen() - b.Unmap().BitLen() })
	var failed error
	for _, ip := range ips {
		attempt, cancel := context.WithTimeout(ctx, dialTimeout)
		conn, err := c.dial(attempt, network, net.JoinHostPort(ip.Unmap().String(), port))
		cancel()
		if err == nil {
			return conn, nil
		}
		failed = errors.Join(failed, err)
	}
	return nil, failed
}

const dialTimeout = 5 * time.Second

// CheckEndpoint 對應 assertSafeS3Endpoint。儲存設定以前用它檢查管理員填的網址，錯誤文字可以直接顯示。
// 讀寫物件時會自己檢查，不必先呼叫。
func (c *Client) CheckEndpoint(ctx context.Context, endpoint string) error {
	host, _, err := parseEndpoint(endpoint)
	if err != nil {
		return err
	}
	if _, ok, err := literal(host); ok || c.simulated() {
		return err
	}
	_, err = c.resolve(ctx, host)
	return err
}

func isEndpointError(err error) (endpointError, bool) {
	var e endpointError
	return e, errors.As(err, &e)
}
