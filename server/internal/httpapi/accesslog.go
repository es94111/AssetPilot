package httpapi

import (
	"fmt"
	"log/slog"
	"net/http"
	"runtime/debug"
	"time"

	"github.com/es94111/AssetPilot/server/internal/obs"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

// recorder 記下狀態碼與送出的位元組數。Unwrap 讓轉送時仍可即時送出串流。
type recorder struct {
	http.ResponseWriter
	status int
	bytes  int64
}

func (w *recorder) Unwrap() http.ResponseWriter { return w.ResponseWriter }

func (w *recorder) WriteHeader(status int) {
	if w.status == 0 && (status >= 200 || status == http.StatusSwitchingProtocols) {
		w.status = status
	}
	w.ResponseWriter.WriteHeader(status)
}

func (w *recorder) Write(b []byte) (int, error) {
	if w.status == 0 {
		w.status = http.StatusOK
	}
	n, err := w.ResponseWriter.Write(b)
	w.bytes += int64(n)
	return n, err
}

// accessLog 記錄每個請求，並攔下沒有被處理的 panic。
//
// 只記方法、路徑、狀態碼、大小和時間。查詢字串可能有邀請碼、OAuth code 等權杖，
// 標頭有 Cookie 與 Authorization，所以都不記。來源 IP 屬於個人資料，也不記。
func accessLog(log *slog.Logger, now func() time.Time, next http.Handler) http.Handler {
	return http.HandlerFunc(func(rw http.ResponseWriter, r *http.Request) {
		start, w := now(), &recorder{ResponseWriter: rw}
		path := textx.Slice(r.URL.Path, 200)
		done := func(level slog.Level, msg string, extra ...any) {
			log.Log(r.Context(), level, msg, append([]any{
				"method", textx.Slice(r.Method, 20), "path", path, "status", w.status,
				"bytes", w.bytes, "ms", now().Sub(start).Milliseconds(),
			}, extra...)...)
		}
		defer func() {
			p := recover()
			if p == nil {
				if w.status == 0 {
					w.status = http.StatusOK // 標準庫會補上 200
				}
				done(slog.LevelInfo, "請求")
				return
			}
			if p == http.ErrAbortHandler { //nolint:errorlint // recover 得到的是 any，標準庫規定直接比對這個值
				done(slog.LevelInfo, "連線中斷")
				panic(p)
			}
			sent := w.status != 0
			if !sent {
				_ = failure(http.StatusInternalServerError, `{"error":"伺服器發生錯誤，請稍後再試"}`).send(w)
			}
			done(slog.LevelError, "請求處理異常", "panic", fmt.Sprint(p), "stack", string(debug.Stack()))
			obs.Capture(r, fmt.Errorf("請求處理異常: %v", p))
			if sent {
				panic(http.ErrAbortHandler) // 已送出一半，只能中斷連線，讓對方知道內容不完整
			}
		}()
		next.ServeHTTP(w, r)
	})
}
