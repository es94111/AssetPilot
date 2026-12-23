package mcpauth

import (
	"context"
	"crypto/tls"
	"encoding/json"
	"io"
	"net"
	"net/http"
	"net/netip"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

const (
	metadataMaxBytes = 5 << 10
	metadataMaxKept  = 500
	jwksMaxKept      = 100
	cacheMaxAge      = time.Hour
	cacheDefaultAge  = 5 * time.Minute
	lookupTimeout    = 5 * time.Second
	fetchTimeout     = 10 * time.Second
)

// outbound 讀取 AI 工具公開的描述檔與公鑰。
//
// 網址由外人提供，所以不能用 core.Deps.HTTP：要先查出所有 IP、確認都是公開位址，
// 再直接連到檢查過的那個 IP。只檢查網址文字的話，對方可以在檢查後改變網域的解析結果，
// 讓伺服器連進內網。轉址也不跟隨。
type outbound struct {
	lookup  func(ctx context.Context, host string) ([]netip.Addr, error)
	dial    func(ctx context.Context, network, address string) (net.Conn, error)
	tls     *tls.Config
	clients *httpapi.TTLMap[string, cachedClient]
	keys    *httpapi.TTLMap[string, cachedKeys]
	loading chan struct{} // 同時讀取的上限
	now     func() time.Time
}

type cachedClient struct {
	client    *Client
	expiresAt time.Time
}

type cachedKeys struct {
	keys      []any
	expiresAt time.Time
}

func newOutbound(env config.Env, now func() time.Time) *outbound {
	roots, _ := config.ExtraCAs(env) // 讀不到時主程式已經寫過警告，這裡只信任系統憑證
	return &outbound{
		lookup: func(ctx context.Context, host string) ([]netip.Addr, error) {
			return net.DefaultResolver.LookupNetIP(ctx, "ip", host)
		},
		dial:    (&net.Dialer{}).DialContext,
		tls:     &tls.Config{RootCAs: roots, MinVersion: tls.VersionTLS12},
		clients: httpapi.NewTTLMap[string, cachedClient](cacheMaxAge, metadataMaxKept, now),
		keys:    httpapi.NewTTLMap[string, cachedKeys](cacheMaxAge, jwksMaxKept, now),
		loading: make(chan struct{}, metadataMaxKept),
		now:     now,
	}
}

// metadataClient 對應 getClientIdMetadataDocument。
func (o *outbound) metadataClient(ctx context.Context, clientID string) (*Client, error) {
	if hit, ok := o.clients.Get(clientID); ok && hit.expiresAt.After(o.now()) {
		return hit.client, nil
	}
	select {
	case o.loading <- struct{}{}:
		defer func() { <-o.loading }()
	default:
		return nil, &Error{"invalid_client", "Too many client metadata requests are in progress", http.StatusTooManyRequests}
	}
	body, cacheControl, err := o.fetch(ctx, clientID, "Client metadata document", metadataMaxBytes, "application/json")
	if err != nil {
		return nil, err
	}
	client, err := validateMetadataDocument(clientID, body)
	if err != nil {
		return nil, err
	}
	if age := maxAge(cacheControl); age > 0 {
		o.clients.Set(clientID, cachedClient{client, o.now().Add(age)})
	}
	return client, nil
}

// clientKeys 對應 getClientJwks。refresh 為 true 時不使用暫存。
func (s *Service) clientKeys(ctx context.Context, c *Client, refresh bool) ([]any, error) {
	if c.JWKSURI == "" {
		return nil, denied("Client metadata does not provide jwks_uri")
	}
	o := s.out
	if hit, ok := o.keys.Get(c.JWKSURI); ok && !refresh && hit.expiresAt.After(o.now()) {
		return hit.keys, nil
	}
	body, cacheControl, err := o.fetch(ctx, c.JWKSURI, "Client JWKS", assertionMaxBytes, "application/json, application/jwk-set+json")
	if err != nil {
		return nil, err
	}
	document, _ := body.(map[string]any)
	keys, ok := document["keys"].([]any)
	if !ok {
		return nil, denied("Client JWKS is invalid")
	}
	age := maxAge(cacheControl)
	if age == 0 {
		age = cacheDefaultAge
	}
	o.keys.Set(c.JWKSURI, cachedKeys{keys, o.now().Add(age)})
	return keys, nil
}

var (
	uncacheable = regexp.MustCompile(`(?i)\bno-(?:store|cache)\b`)
	maxAgeValue = regexp.MustCompile(`(?i)(?:^|,)\s*max-age=(\d+)`)
)

// maxAge 對應 cacheMaxAgeMs，最長一小時。
func maxAge(cacheControl string) time.Duration {
	if cacheControl == "" || uncacheable.MatchString(cacheControl) {
		return 0
	}
	m := maxAgeValue.FindStringSubmatch(cacheControl)
	if m == nil {
		return cacheDefaultAge
	}
	seconds, err := strconv.ParseInt(m[1], 10, 32)
	if err != nil {
		return cacheMaxAge
	}
	return min(time.Duration(seconds)*time.Second, cacheMaxAge)
}

// fetch 對應 fetchPinnedJson。label 用在錯誤文字。
func (o *outbound) fetch(ctx context.Context, address, label string, limit int64, accept string) (body any, cacheControl string, err error) {
	invalid := func(message string) (any, string, error) { return nil, "", fail("invalid_client", message) }
	u, ok := parseURL(address)
	if !ok {
		return invalid(label + " URL is invalid")
	}
	if u.scheme != "https" || u.credentials || u.fragment != "" || textx.Len(address) > metadataMaxBytes {
		return invalid(label + " URL must use HTTPS without credentials or a fragment")
	}
	host := strings.Trim(u.host, "[]")
	addrs, err := o.resolve(ctx, host)
	if err != nil {
		return invalid("Unable to resolve the " + strings.ToLower(label) + " hostname")
	}
	if len(addrs) == 0 || slices.ContainsFunc(addrs, func(a netip.Addr) bool { return !isPublicIP(a.String()) }) {
		return invalid(label + " hostname does not resolve exclusively to public addresses")
	}
	// 部分部署環境只有 IPv4 能連外，所以優先使用 IPv4。
	pinned := addrs[max(0, slices.IndexFunc(addrs, netip.Addr.Is4))]
	port := u.port
	if port == "" {
		port = "443"
	}
	transport := &http.Transport{
		DialContext: func(ctx context.Context, _, _ string) (net.Conn, error) {
			return o.dial(ctx, "tcp", net.JoinHostPort(pinned.String(), port))
		},
		TLSClientConfig:        o.tls.Clone(),
		DisableKeepAlives:      true,
		DisableCompression:     true, // 避免很小的壓縮檔展開成很大的內容
		MaxResponseHeaderBytes: 16 << 10,
	}
	transport.TLSClientConfig.ServerName = host
	ctx, cancel := context.WithTimeout(ctx, fetchTimeout)
	defer cancel()
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, u.href(), nil)
	if err != nil {
		return invalid(label + " URL is invalid")
	}
	req.Header.Set("Accept", accept)
	req.Header.Set("User-Agent", "AssetPilot-MCP-OAuth/1.0")
	res, err := transport.RoundTrip(req) // 直接用 Transport，不會跟隨轉址
	if err != nil {
		return invalid(unreachable(ctx, label))
	}
	defer func() { _ = res.Body.Close() }()
	if res.StatusCode != http.StatusOK {
		return invalid(label + " endpoint returned HTTP " + strconv.Itoa(res.StatusCode))
	}
	contentType := strings.ToLower(res.Header.Get("Content-Type"))
	if !strings.Contains(contentType, "application/json") && !strings.Contains(contentType, "+json") {
		return invalid(label + " endpoint must return JSON")
	}
	raw, err := io.ReadAll(io.LimitReader(res.Body, limit+1))
	switch {
	case res.ContentLength > limit || int64(len(raw)) > limit:
		return invalid(label + " is too large")
	case err != nil:
		return invalid(unreachable(ctx, label))
	case json.Unmarshal(raw, &body) != nil:
		return invalid(label + " is not valid JSON")
	}
	return body, strings.Join(res.Header.Values("Cache-Control"), ", "), nil
}

func unreachable(ctx context.Context, label string) string {
	if ctx.Err() != nil {
		return label + " request timed out"
	}
	return "Unable to retrieve " + strings.ToLower(label)
}

func (o *outbound) resolve(ctx context.Context, host string) ([]netip.Addr, error) {
	if ip, err := netip.ParseAddr(host); err == nil {
		return []netip.Addr{ip}, nil
	}
	ctx, cancel := context.WithTimeout(ctx, lookupTimeout)
	defer cancel()
	addrs, err := o.lookup(ctx, host)
	for i := range addrs {
		addrs[i] = addrs[i].Unmap() // 標準庫可能把 IPv4 寫成 ::ffff:1.2.3.4
	}
	return addrs, err
}
