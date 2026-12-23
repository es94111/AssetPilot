package httpapi

import (
	"bytes"
	"errors"
	"io"
	"net/http"
	"os"
	"sync/atomic"
	"time"
)

// maxBody 與 Next.js 的 proxyClientMaxBodySize 預設值相同，剛好 10 MiB 仍可通過。
//
// 超過時 Next.js 不回 413，而是把內容截斷後交給路由，路由再因為格式錯誤回 400。
// 這裡改成直接回 413，截斷的內容不會進到處理函式。
const maxBody = 10 << 20

// bodyTimeout 是收完請求內容的期限，與 Node 的 requestTimeout 相同。
// 沒有期限的話，只送標頭不送內容的連線會永遠留著，不必登入就能一直累積。
var bodyTimeout = 5 * time.Minute // 測試會改短

// timedBody 是有收取期限的請求內容，見 timeBody。
type timedBody struct {
	io.ReadCloser
	c       *http.ResponseController
	expired atomic.Bool // 期限到了還沒收完。轉送時由另一個 goroutine 讀取
}

func (b *timedBody) Read(p []byte) (int, error) {
	n, err := b.ReadCloser.Read(p)
	switch {
	case errors.Is(err, io.EOF):
		_ = b.c.SetReadDeadline(time.Time{})
	case errors.Is(err, os.ErrDeadlineExceeded):
		b.expired.Store(true)
	}
	return n, err
}

// timeBody 替請求內容加上收取期限。真的讀到結尾才取消，之後的處理和回應不受影響。
//
// 沒讀到結尾就要保留期限。標準庫送出回應前會再等剩下的內容，沒有期限的話連線永遠關不掉。
func timeBody(w http.ResponseWriter, r *http.Request) {
	c := http.NewResponseController(w)
	_ = c.SetReadDeadline(time.Now().Add(bodyTimeout)) // 測試用的 ResponseWriter 不支援，略過即可
	r.Body = &timedBody{ReadCloser: r.Body, c: c}
}

// slowBody 是內容沒有在期限內收完的回應，與 Node 的 requestTimeout 相同。
func slowBody(w http.ResponseWriter) {
	w.Header().Set("Connection", "close")
	_ = Empty(http.StatusRequestTimeout).send(w)
}

// limitBody 先把內容讀進記憶體再交給處理函式，已經送出回應時回傳 false。
//
// Next.js 也是先讀完才執行路由。內容沒讀完就回應時，標準庫會中斷連線，
// 還在上傳的使用者只會看到網路錯誤，看不到真正的訊息。
func limitBody(w http.ResponseWriter, r *http.Request) bool {
	if r.ContentLength == 0 {
		return true
	}
	timeBody(w, r)
	if unproxied(r.URL.EscapedPath()) { // /monitoring 自己讀取內容，上限是 20 MiB
		return true
	}
	if r.ContentLength <= maxBody {
		b, err := io.ReadAll(io.LimitReader(r.Body, maxBody+1))
		if errors.Is(err, os.ErrDeadlineExceeded) {
			slowBody(w)
			return false
		}
		if err != nil {
			_ = failure(http.StatusBadRequest, `{"error":"無效的請求內容"}`).send(w)
			return false
		}
		if len(b) <= maxBody {
			r.Body = io.NopCloser(bytes.NewReader(b))
			return true
		}
	}
	reject(w, r, failure(http.StatusRequestEntityTooLarge, `{"error":"請求內容過大"}`))
	return false
}

// reject 送出不需要讀內容就能決定的回應。先讀掉剩下的內容，使用者才收得到訊息；
// 內容不保留，太大時仍直接中斷。
func reject(w http.ResponseWriter, r *http.Request, resp *Response) {
	timeBody(w, r)
	_, _ = io.CopyN(io.Discard, r.Body, 3*maxBody)
	_ = resp.send(w)
}
