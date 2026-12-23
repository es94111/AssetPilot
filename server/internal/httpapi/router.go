package httpapi

import (
	"log/slog"
	"net/http"
	"net/http/httputil"
	"net/url"
	"slices"
	"strings"
)

// Router 決定每個操作由 Go 還是舊的 Next.js 處理。
//
// 只有「已登記，而且所屬群組已開啟」的操作才走 Go；其餘一律轉給 Next。
// 要退回時，把群組從 GO_ROUTES 拿掉再重啟即可，不必改程式。
type Router struct {
	Log     *slog.Logger // 沒設定時使用 slog.Default()
	enabled map[string]bool
	mux     *http.ServeMux
	legacy  http.Handler
	owned   []string
}

func NewRouter(goRoutes string, legacy http.Handler) *Router {
	rt := &Router{enabled: map[string]bool{}, mux: http.NewServeMux(), legacy: legacy}
	for _, g := range strings.Split(goRoutes, ",") {
		if g = strings.TrimSpace(g); g != "" {
			rt.enabled[g] = true
		}
	}
	return rt
}

// Handle 登記一個操作，例如 Handle("accounts", "GET /api/accounts/{id}", h)。
func (rt *Router) Handle(group, pattern string, h http.HandlerFunc) {
	if rt.enabled[group] || rt.enabled["all"] {
		rt.mux.HandleFunc(pattern, h)
		rt.owned = append(rt.owned, pattern)
	}
}

// API 登記一個回傳 Response 的處理函式。領域套件都用這個，例如
//
//	rt.API("accounts", "POST /api/accounts", d.Access.LedgerWrite(create))
func (rt *Router) API(group, pattern string, h Handler) {
	log := rt.Log
	if log == nil {
		log = slog.Default()
	}
	rt.Handle(group, pattern, Serve(log, h))
}

// Owned 供測試核對「哪些操作已經由 Go 處理」。
func (rt *Router) Owned() []string { return slices.Sorted(slices.Values(rt.owned)) }

func (rt *Router) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	if _, pattern := rt.mux.Handler(r); pattern != "" {
		rt.mux.ServeHTTP(w, r) // 經由 mux 才會填好 PathValue
		return
	}
	rt.legacy.ServeHTTP(w, r)
}

// LegacyProxy 把請求原樣轉給 Next.js。
func LegacyProxy(target *url.URL) http.Handler {
	return &httputil.ReverseProxy{
		FlushInterval: -1, // 串流回應不緩衝
		Rewrite: func(pr *httputil.ProxyRequest) {
			pr.SetURL(target)
			pr.Out.Host = pr.In.Host // CSRF 檢查會用到原本的網域
			// Rewrite 模式預設會拿掉這些標頭，必須原樣放回去。
			for _, name := range []string{"Forwarded", "X-Forwarded-For", "X-Forwarded-Host", "X-Forwarded-Proto"} {
				if v, ok := pr.In.Header[name]; ok {
					pr.Out.Header[name] = v
				}
			}
			// 沒有外層代理時，補上真正的來源，否則所有人都會變成 127.0.0.1。
			if len(pr.In.Header["X-Forwarded-For"]) == 0 {
				pr.Out.Header.Set("X-Forwarded-For", socketIP(pr.In))
			}
		},
	}
}
