package httpapi

import (
	"bytes"
	"io"
	"net/http"
)

// maxBody 與 Next.js 的 proxyClientMaxBodySize 預設值相同，剛好 10 MiB 仍可通過。
//
// 超過時 Next.js 不回 413，而是把內容截斷後交給路由，路由再因為格式錯誤回 400。
// 這裡改成直接回 413，截斷的內容不會進到處理函式。
const maxBody = 10 << 20

// limitBody 先把內容讀進記憶體再交給處理函式，已經送出回應時回傳 false。
//
// Next.js 也是先讀完才執行路由。內容沒讀完就回應時，標準庫會中斷連線，
// 還在上傳的使用者只會看到網路錯誤，看不到真正的訊息。
func limitBody(w http.ResponseWriter, r *http.Request) bool {
	if r.ContentLength == 0 || unproxied(r.URL.EscapedPath()) { // /monitoring 自己限制 20 MiB
		return true
	}
	if r.ContentLength <= maxBody {
		b, err := io.ReadAll(io.LimitReader(r.Body, maxBody+1))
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
	_, _ = io.CopyN(io.Discard, r.Body, 3*maxBody)
	_ = resp.send(w)
}
