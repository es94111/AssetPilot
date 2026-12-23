package auth

import (
	"net/http"
	"net/url"
	"regexp"
	"slices"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
)

func safeMethod(method string) bool {
	switch strings.ToUpper(method) {
	case http.MethodGet, http.MethodHead, http.MethodOptions:
		return true
	}
	return false
}

// originAllowed 對應 lib/apiHelpers.ts 的 isOriginAllowed。
func (s *Service) originAllowed(r *http.Request) bool {
	raw := httpapi.Header(r.Header, "Origin")
	if raw == "" {
		raw = httpapi.Header(r.Header, "Referer")
	}
	origin := normalizeOrigin(raw)
	if origin == "" {
		return false
	}
	var allowed []string
	for _, v := range strings.Split(s.Env.Get("ALLOWED_ORIGINS"), ",") {
		if v = jsin.Trim(v); v != "" {
			allowed = append(allowed, v)
		}
	}
	if len(allowed) == 0 {
		return slices.Contains(s.requestOrigins(r), origin)
	}
	return slices.Contains(allowed, origin) || slices.Contains(allowed, raw)
}

var loopbackHost = regexp.MustCompile(`^(127(\.\d{1,3}){3}|\[::1\]|localhost)$`)

// requestOrigins 對應 getRequestOriginCandidates，沒有設定 ALLOWED_ORIGINS 時使用。
//
// 第一個來自 request.url。Next.js 用自己監聽的主機和連接埠組成，不是請求的 Host。
// 第二個來自轉送標頭。代理沒有送 X-Forwarded-Proto 時，Next.js 會依連線補上 http 或 https。
func (s *Service) requestOrigins(r *http.Request) []string {
	proto := httpapi.Header(r.Header, "X-Forwarded-Proto")
	own := "http"
	if r.TLS != nil || strings.Contains(proto, "https") {
		own = "https"
	}
	if proto == "" {
		proto = own
	}
	host, port := s.Env.Get("HOSTNAME"), s.Env.Get("PORT")
	if strings.Contains(host, ":") {
		host = "[" + host + "]"
	}
	if host == "" || loopbackHost.MatchString(host) {
		host = "localhost"
	}
	if port == "" {
		port = "3000"
	}
	out := []string{normalizeOrigin(own + "://" + host + ":" + port)}
	forwarded := httpapi.Header(r.Header, "X-Forwarded-Host")
	if forwarded == "" {
		forwarded = r.Host
	}
	if forwarded != "" {
		out = append(out, proto+"://"+forwarded)
	}
	return out
}

// normalizeOrigin 取出網址的 protocol//host。無法解析時回傳空字串，一律視為不允許。
func normalizeOrigin(raw string) string {
	u, err := url.Parse(raw)
	if err != nil || u.Scheme == "" || u.Host == "" {
		return ""
	}
	host := strings.ToLower(u.Host)
	switch u.Scheme { // url.Parse 已轉成小寫
	case "http":
		host = strings.TrimSuffix(host, ":80")
	case "https":
		host = strings.TrimSuffix(host, ":443")
	}
	return u.Scheme + "://" + strings.TrimSuffix(host, ":")
}
