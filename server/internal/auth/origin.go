package auth

import (
	"net/http"
	"net/url"
	"regexp"
	"slices"
	"strings"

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
	raw := joined(r, "Origin")
	if raw == "" {
		raw = r.Header.Get("Referer")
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
	proto := joined(r, "X-Forwarded-Proto")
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
	forwarded := joined(r, "X-Forwarded-Host")
	if forwarded == "" {
		forwarded = r.Host
	}
	if forwarded != "" {
		out = append(out, proto+"://"+forwarded)
	}
	return out
}

// joined 對應 headers.get：Node 把重複的標頭用逗號接在一起。只取第一個會放行夾帶兩個來源的請求。
func joined(r *http.Request, name string) string {
	return strings.Join(r.Header.Values(name), ", ")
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
