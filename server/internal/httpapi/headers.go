package httpapi

import (
	"net/http"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/config"
)

type headerRule struct {
	matches func(path string) bool
	headers [][2]string
}

func exactly(want string) func(string) bool { return func(p string) bool { return p == want } }
func under(prefix string) func(string) bool {
	return func(p string) bool { return strings.HasPrefix(p, prefix) }
}

// headerRules 對應 next.config.ts 的 headers()，規則與順序相同。
func headerRules(production bool) []headerRule {
	const noStore = "no-cache, no-store, must-revalidate"
	rules := []headerRule{{exactly("/.well-known/apple-app-site-association"), [][2]string{
		{"Content-Type", "application/json"},
		{"Cache-Control", noStore},
	}}}
	script := "script-src 'self' 'unsafe-inline' 'unsafe-eval' https://accounts.google.com https://challenges.cloudflare.com"
	var security [][2]string
	if production {
		script = "script-src 'self' 'unsafe-inline' https://accounts.google.com https://challenges.cloudflare.com"
		immutable := [][2]string{{"Cache-Control", "public, max-age=31536000, immutable"}}
		rules = append(rules,
			headerRule{under("/_next/static/"), immutable},
			headerRule{under("/public/"), immutable},
			headerRule{under("/icons/"), [][2]string{{"Cache-Control", "public, max-age=86400, stale-while-revalidate=604800"}}},
			headerRule{exactly("/manifest.webmanifest"), [][2]string{
				{"Cache-Control", "public, max-age=3600, must-revalidate"},
				{"Content-Type", "application/manifest+json"},
			}},
			headerRule{exactly("/sw.js"), [][2]string{{"Cache-Control", noStore}, {"Service-Worker-Allowed", "/"}}},
		)
		security = [][2]string{{"Strict-Transport-Security", "max-age=31536000; includeSubDomains"}}
	}
	security = append(security, [][2]string{
		{"X-Content-Type-Options", "nosniff"},
		{"X-Frame-Options", "SAMEORIGIN"},
		{"X-XSS-Protection", "1; mode=block"},
		{"Referrer-Policy", "strict-origin-when-cross-origin"},
		{"Permissions-Policy", "camera=(), microphone=(), geolocation=()"},
		{"Content-Security-Policy", strings.Join([]string{
			"default-src 'self'",
			script,
			"worker-src 'self'",
			"manifest-src 'self'",
			"style-src 'self' 'unsafe-inline' https://fonts.googleapis.com https://cdnjs.cloudflare.com",
			"font-src 'self' https://fonts.gstatic.com https://cdnjs.cloudflare.com",
			"img-src 'self' data: https:",
			"connect-src 'self' https://accounts.google.com https://challenges.cloudflare.com",
			"frame-src https://accounts.google.com https://challenges.cloudflare.com",
			"object-src 'none'",
			"base-uri 'self'",
			"form-action 'self'",
		}, "; ")},
	}...)
	return append(rules, headerRule{under("/"), security})
}

// configHeaders 先放好標頭，處理函式可以覆寫。
// 轉給 Next.js 的請求由 LegacyProxy 拿掉這些標頭，改用 Next.js 自己的，才不會重複。
func configHeaders(env config.Env, next http.Handler) http.Handler {
	rules := headerRules(env.Production())
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		for _, rule := range rules {
			if !rule.matches(r.URL.EscapedPath()) {
				continue
			}
			for _, h := range rule.headers {
				w.Header().Set(h[0], h[1])
			}
		}
		next.ServeHTTP(w, r)
	})
}
