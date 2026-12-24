package auth

import (
	"context"
	"net/http"
	"net/url"
	"regexp"
	"strings"
	"time"

	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
)

const (
	countryTTL     = time.Hour
	countryTimeout = 2500 * time.Millisecond
	// Node 的快取沒有上限。IP 可以偽造，這裡設上限，避免記憶體被灌爆。
	countryCacheMax = 10_000
)

type cachedCountry struct {
	name string
	at   time.Time
}

// headerCountry 對應 getCountryFromHeaders。XX 和 T1 是 Cloudflare 表示未知與 Tor 的代碼。
func headerCountry(r *http.Request) *string {
	v := strings.ToUpper(jsin.Trim(httpapi.Header(r.Header, "CF-IPCountry")))
	if v == "" || v == "XX" || v == "T1" {
		return nil
	}
	return &v
}

var privateIP = regexp.MustCompile(`^(::1$|localhost$|127\.|10\.|192\.168\.|169\.254\.|172\.(1[6-9]|2\d|3[01])\.|fc|fd|fe80:)`)

// IPCountry 對應 fetchIpCountry。會連到 ipinfo.io，不要在交易裡或回應送出前呼叫。
// 內部網路回傳 LOCAL，查不到回傳 -，結果保留一小時。
func (s *Service) IPCountry(ctx context.Context, ip string) string {
	ip = jsin.Trim(ip)
	if ip == "" || ip == "unknown" {
		return "-"
	}
	if lower := strings.ToLower(ip); lower == "unknown" || privateIP.MatchString(lower) {
		return "LOCAL"
	}
	now := s.Now()
	s.countryMu.Lock()
	hit, ok := s.countries[ip]
	s.countryMu.Unlock()
	if ok && now.Sub(hit.at) < countryTTL {
		return hit.name
	}
	name := s.fetchCountry(ctx, ip)
	s.countryMu.Lock()
	defer s.countryMu.Unlock()
	if len(s.countries) >= countryCacheMax {
		clear(s.countries)
	}
	s.countries[ip] = cachedCountry{name, now}
	return name
}

// fetchCountry 不回報錯誤內容：錯誤訊息含有完整網址，裡面有 IPINFO_TOKEN。
func (s *Service) fetchCountry(ctx context.Context, ip string) string {
	ctx, cancel := context.WithTimeout(ctx, countryTimeout)
	defer cancel()
	target := "https://ipinfo.io/" + encodeURIComponent(ip) + "/json"
	if token := s.Env.Get("IPINFO_TOKEN"); token != "" {
		target += "?token=" + encodeURIComponent(token)
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, target, nil)
	if err != nil {
		return "-"
	}
	resp, err := s.HTTP.Do(req)
	if err != nil {
		return "-"
	}
	defer func() { _ = resp.Body.Close() }()
	if resp.StatusCode < 200 || resp.StatusCode > 299 {
		return "-"
	}
	country := strings.ToUpper(jsin.Trim(jsin.String(jsin.Read(resp.Body, 64<<10)["country"])))
	if country == "" {
		return "-"
	}
	return country
}

var componentReplacer = strings.NewReplacer("+", "%20", "%21", "!", "%27", "'", "%28", "(", "%29", ")", "%2A", "*")

// encodeURIComponent 對應 JavaScript 的同名函式。
func encodeURIComponent(v string) string { return componentReplacer.Replace(url.QueryEscape(v)) }
