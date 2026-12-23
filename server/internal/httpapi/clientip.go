package httpapi

import (
	"net"
	"net/http"
	"strings"
)

// ClientIP 對應 lib/requestIp.ts。
// trustProxy=false 取 X-Forwarded-For 最後一段；true 取第一段。
func ClientIP(r *http.Request, trustProxy bool) string {
	var parts []string
	for _, p := range strings.Split(strings.Join(r.Header.Values("X-Forwarded-For"), ","), ",") {
		if p = strings.TrimSpace(p); p != "" {
			parts = append(parts, p)
		}
	}
	ip := ""
	switch {
	case len(parts) > 0 && trustProxy:
		ip = parts[0]
	case len(parts) > 0:
		ip = parts[len(parts)-1]
	default:
		// 沒有代理時，Next.js 會自己補上連線位址；Go 要自己做這件事。
		ip = socketIP(r)
	}
	ip = strings.TrimPrefix(strings.ToLower(strings.TrimSpace(ip)), "::ffff:")
	if ip == "" {
		return "unknown"
	}
	return ip
}

func socketIP(r *http.Request) string {
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		return ""
	}
	return host
}
