//go:build parity

package httpapi

import (
	"net/http"

	"github.com/es94111/AssetPilot/server/internal/station"
)

// 每個回應都標上是誰處理的，雙站比對才能確認真的測到 Go，而不是全部轉送。
// 比對工具讀完就移除這個標頭，不會影響比對結果。

func traceGo(group, pattern string, h http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set(station.RouteHeader, group+" "+pattern)
		h(w, r)
	}
}

func traceLegacy(h http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { h.ServeHTTP(forwarded{w}, r) })
}

// forwarded 在送出狀態碼時才加上標記，因為 LegacyProxy 會先清掉所有標頭。
type forwarded struct{ http.ResponseWriter }

func (w forwarded) Unwrap() http.ResponseWriter { return w.ResponseWriter }

func (w forwarded) WriteHeader(status int) {
	w.Header().Set(station.RouteHeader, station.Forwarded)
	w.ResponseWriter.WriteHeader(status)
}
