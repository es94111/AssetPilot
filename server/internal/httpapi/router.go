package httpapi

import (
	"context"
	"errors"
	"log/slog"
	"maps"
	"net"
	"net/http"
	"net/http/httputil"
	"net/url"
	"slices"
	"strings"
	"time"
)

// Router 決定每個操作由 Go 還是舊的 Next.js 處理。
//
// 只有「已登記，而且所屬群組已開啟」的操作才走 Go；其餘一律轉給 Next。
// 要退回時，把群組從 GO_ROUTES 拿掉再重啟即可，不必改程式。
type Router struct {
	Log *slog.Logger // 沒設定時使用 slog.Default()
	// Final 表示所有 API 都已搬到 Go（階段 7）。已登記的路徑收到不支援的方法時，
	// 由 Go 直接回應。過渡期保持 false，因為同一路徑的其他方法可能還在 Next.js。
	Final     bool
	enabled   map[string]bool
	mux       *http.ServeMux
	legacy    http.Handler
	owned     []string
	forwarded map[string]bool
}

func NewRouter(goRoutes string, legacy http.Handler) *Router {
	rt := &Router{enabled: map[string]bool{}, mux: http.NewServeMux(), legacy: traceLegacy(legacy), forwarded: map[string]bool{}}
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
		rt.mux.HandleFunc(pattern, traceGo(group, pattern, h))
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

// Forward 標出還沒搬到 Go 的操作，讓它轉給 Next.js。
//
// GET /api/accounts/{id} 搬過來之後，也會接走還在 Next.js 的 /api/accounts/export，
// 當成編號是 export 的帳戶而回 404。先登記比較明確的樣式就不會被接走。
func (rt *Router) Forward(pattern string) {
	rt.mux.Handle(pattern, rt.legacy)
	rt.forwarded[pattern] = true
}

// Owned 供測試核對「哪些操作已經由 Go 處理」。
func (rt *Router) Owned() []string { return slices.Sorted(slices.Values(rt.owned)) }

// Match 供測試核對這個請求由哪個 Go 樣式處理，轉給 Next.js 時是空字串。
func (rt *Router) Match(r *http.Request) string {
	if !rt.owns(r, r.Method) {
		return ""
	}
	_, pattern := rt.mux.Handler(r)
	return pattern
}

func (rt *Router) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	if rt.owns(r, r.Method) {
		if limitBody(w, r) {
			rt.mux.ServeHTTP(w, browserQuery(r)) // 經由 mux 才會填好 PathValue
		}
		return
	}
	if rt.Final && rt.answerMethod(w, r) {
		return
	}
	if r.ContentLength != 0 {
		timeBody(w, r)
	}
	rt.legacy.ServeHTTP(w, r)
}

func (rt *Router) owns(r *http.Request, method string) bool {
	asked := *r
	asked.Method = method
	_, pattern := rt.mux.Handler(&asked)
	return pattern != "" && !rt.forwarded[pattern] && literalMatch(pattern, r.URL.EscapedPath())
}

// literalMatch 要求固定的路徑片段逐字相同。
//
// 標準庫會先解碼再比對，/api/%68ealth 會被當成 /api/health，Next.js 則回 404。
// 入口檢查看的是未解碼的路徑，兩邊看法不同就可能繞過登入限流。
// 路徑需要整理時 ServeMux 會回傳轉址，也因為片段不同而在這裡排除。
func literalMatch(pattern, path string) bool {
	_, want, _ := strings.Cut(pattern, " ")
	wanted, got := strings.Split(want, "/"), strings.Split(path, "/")
	for i, segment := range wanted {
		switch {
		case segment == "" && i == len(wanted)-1, strings.HasSuffix(segment, "...}"):
			return true
		case i >= len(got):
			return false
		case !strings.HasPrefix(segment, "{") && segment != got[i]:
			return false
		}
	}
	return len(wanted) == len(got)
}

// browserQuery 把查詢字串改寫成標準庫看得懂的等值寫法，處理函式才能直接用 r.URL.Query()。
// 標準庫會默默丟掉含有分號或錯誤 % 的參數，Node 則會保留。
func browserQuery(r *http.Request) *http.Request {
	if !strings.ContainsAny(r.URL.RawQuery, ";%") {
		return r
	}
	clean, u := *r, *r.URL
	u.RawQuery = parseQuery(u.RawQuery).encode(formEscape)
	clean.URL = &u
	return &clean
}

var routeMethods = []string{
	http.MethodDelete, http.MethodGet, http.MethodHead, http.MethodOptions,
	http.MethodPatch, http.MethodPost, http.MethodPut,
}

// answerMethod 對應 Next.js 的 autoImplementMethods。OPTIONS 回 204 與 Allow；
// 其他不支援的方法回 405，但沒有 Allow；不認得的方法回 400。
func (rt *Router) answerMethod(w http.ResponseWriter, r *http.Request) bool {
	var allow []string
	for _, method := range routeMethods {
		if rt.owns(r, method) {
			allow = append(allow, method)
		}
	}
	switch {
	case len(allow) == 0:
		return false
	case r.Method == http.MethodOptions:
		allow = append(allow, http.MethodOptions)
		slices.Sort(allow)
		w.Header().Set("Allow", strings.Join(allow, ", "))
		w.WriteHeader(http.StatusNoContent)
	case slices.Contains(routeMethods, r.Method):
		w.WriteHeader(http.StatusMethodNotAllowed)
	default:
		w.WriteHeader(http.StatusBadRequest)
	}
	return true
}

// LegacyProxy 把請求原樣轉給 Next.js。
func LegacyProxy(target *url.URL) http.Handler {
	proxy := httputil.ReverseProxy{
		FlushInterval: -1, // 串流回應不緩衝
		Transport: &http.Transport{
			Proxy:               nil,                                                  // 這是內部連線，經過 HTTP_PROXY 會把登入 Cookie 送給代理
			DialContext:         (&net.Dialer{Timeout: 30 * time.Second}).DialContext, // 自訂 Transport 沒有預設的連線期限
			MaxIdleConnsPerHost: 64,
			// Node 閒置 5 秒就關閉連線。比它早放掉，才不會剛好用到正在關閉的連線。
			IdleConnTimeout: 4 * time.Second,
		},
		Rewrite: func(pr *httputil.ProxyRequest) {
			pr.SetURL(target)
			pr.Out.URL.RawQuery = pr.In.URL.RawQuery // 標準庫會先刪掉寫法不標準的參數，要放回原文
			pr.Out.Host = pr.In.Host                 // CSRF 檢查會用到原本的網域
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
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		// Next.js 的回應已經有完整的標頭，先拿掉 Go 準備的那一份才不會重複。
		// 連不上 Next.js 時是由 Go 回應，再放回去。
		ours := maps.Clone(w.Header())
		clear(w.Header())
		body, _ := r.Body.(*timedBody)
		p := proxy
		p.ErrorHandler = func(w http.ResponseWriter, r *http.Request, err error) {
			slow := body != nil && body.expired.Load() // 讀取逾時也會取消請求，不能當成使用者已離開
			if !slow && (errors.Is(err, context.Canceled) || errors.Is(r.Context().Err(), context.Canceled)) {
				// 使用者已離開，轉送中的請求也跟著取消。中斷連線，不要記成 502。
				// 離開的同時剛好也連不上，得到的會是連線錯誤，所以另外看請求本身。
				panic(http.ErrAbortHandler)
			}
			clear(w.Header())
			maps.Copy(w.Header(), ours)
			if slow {
				slowBody(w)
				return
			}
			slog.Error("無法轉送給 Next.js", "method", r.Method, "path", r.URL.Path, "err", err)
			_ = failure(http.StatusBadGateway, `{"error":"伺服器發生錯誤，請稍後再試"}`).send(w)
		}
		p.ServeHTTP(w, r)
	})
}
