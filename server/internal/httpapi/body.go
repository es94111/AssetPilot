package httpapi

import (
	"bytes"
	"errors"
	"io"
	"net/http"
	"os"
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

// readBody 在期限內執行 read。成功後取消期限，處理函式和回應不受影響。
// 失敗時保留期限，否則標準庫在結束前會再等剩下的內容，連線還是關不掉。
func readBody(w http.ResponseWriter, read func() error) error {
	c := http.NewResponseController(w)
	_ = c.SetReadDeadline(time.Now().Add(bodyTimeout)) // 測試用的 ResponseWriter 不支援，略過即可
	err := read()
	if err == nil || errors.Is(err, io.EOF) {
		_ = c.SetReadDeadline(time.Time{})
	}
	return err
}

// limitBody 先把內容讀進記憶體再交給處理函式，已經送出回應時回傳 false。
//
// Next.js 也是先讀完才執行路由。內容沒讀完就回應時，標準庫會中斷連線，
// 還在上傳的使用者只會看到網路錯誤，看不到真正的訊息。
func limitBody(w http.ResponseWriter, r *http.Request) bool {
	if r.ContentLength == 0 {
		return true
	}
	if unproxied(r.URL.EscapedPath()) { // /monitoring 自己讀取內容，上限是 20 MiB
		_ = http.NewResponseController(w).SetReadDeadline(time.Now().Add(bodyTimeout))
		return true
	}
	if r.ContentLength <= maxBody {
		var b []byte
		err := readBody(w, func() (err error) { b, err = io.ReadAll(io.LimitReader(r.Body, maxBody+1)); return err })
		if errors.Is(err, os.ErrDeadlineExceeded) {
			w.Header().Set("Connection", "close")
			_ = Empty(http.StatusRequestTimeout).send(w)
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
	_ = readBody(w, func() error { _, err := io.CopyN(io.Discard, r.Body, 3*maxBody); return err })
	_ = resp.send(w)
}
