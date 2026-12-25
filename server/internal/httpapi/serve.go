package httpapi

import (
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"runtime/debug"

	"github.com/es94111/AssetPilot/server/internal/obs"
	"github.com/es94111/AssetPilot/server/internal/store"
)

// Handler 處理一個請求。要拒絕請求就回傳 Reject 或 RejectBody；
// 其他錯誤一律變成 500，細節只寫進紀錄。
type Handler func(*http.Request) (*Response, error)

// RejectError 帶著要送給使用者的回應。
//
// 可以從 store.InTx 的函式裡直接回傳：交易會先還原，錯誤再一路傳到 Serve 送出。
type RejectError struct{ Response *Response }

func (e *RejectError) Error() string {
	return fmt.Sprintf("請求被拒絕，狀態碼 %d", e.Response.Status)
}

// Reject 對應 NextResponse.json({ error: message }, { status })。
func Reject(status int, message string) error {
	return RejectBody(status, map[string]any{"error": message})
}

// RejectBody 用於錯誤回應還有 error 以外的欄位時。
func RejectBody(status int, body any) error {
	resp, err := JSON(status, body)
	if err != nil {
		return err
	}
	return &RejectError{resp}
}

// Call 執行 h，把 panic 轉成錯誤，讓稽核等外層工作照常完成。
func Call(h Handler, r *http.Request) (resp *Response, err error) {
	defer func() {
		p := recover()
		if p == nil {
			return
		}
		if p == http.ErrAbortHandler { //nolint:errorlint // recover 得到的是 any，標準庫規定直接比對這個值
			panic(p)
		}
		resp, err = nil, fmt.Errorf("處理函式異常中止: %v\n%s", p, debug.Stack())
	}()
	return h(r)
}

// Settle 決定最後要送出的回應。非預期的錯誤不會把內部訊息傳給使用者。
func Settle(log *slog.Logger, r *http.Request, resp *Response, err error) *Response {
	if err == nil && resp == nil {
		err = errors.New("處理函式沒有回傳回應")
	}
	var reject *RejectError
	switch {
	case err == nil:
		return resp
	case errors.As(err, &reject):
		return reject.Response
	case r.Context().Err() == nil && store.IsUnavailable(err):
		log.Warn("資料庫無法連線", "method", r.Method, "path", obs.RequestPath(r), "err", err)
		return failure(http.StatusServiceUnavailable, `{"error":"資料庫目前無法連線，請稍後再試","code":"DATABASE_UNAVAILABLE"}`)
	case errors.Is(err, store.ErrLedgerGone):
		return failure(http.StatusNotFound, `{"error":"找不到帳本或沒有存取權"}`)
	case store.IsBadText(err): // 正常的輸入不會有空字元，不必當成伺服器錯誤。Node 會回 500
		return failure(http.StatusBadRequest, `{"error":"內容含有無法儲存的字元"}`)
	case r.Context().Err() != nil:
		log.Debug("使用者已離開，請求中止", "method", r.Method, "path", obs.RequestPath(r))
	default:
		log.Error("請求處理失敗", "method", r.Method, "path", obs.RequestPath(r), "err", err)
		obs.Capture(r, err)
	}
	return failure(http.StatusInternalServerError, `{"error":"伺服器發生錯誤，請稍後再試"}`)
}

func failure(status int, body string) *Response {
	return Bytes(status, "application/json", []byte(body))
}

// Serve 把 Handler 接上標準庫的路由。
func Serve(log *slog.Logger, h Handler) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		resp, err := Call(h, r)
		drain(r)
		if err := compress(r, Settle(log, r, resp, err)).send(w); err != nil {
			log.Debug("回應沒有完整送出", "method", r.Method, "path", obs.RequestPath(r), "err", err)
		}
	}
}
