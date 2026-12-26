package httpapi

import (
	"bytes"
	"errors"
	"io"
	"net/http"
	"os"
	"strings"
	"sync/atomic"
	"time"
)

const (
	// maxBody 與 Next.js 的 proxyClientMaxBodySize 預設值相同，剛好 10 MiB 仍可通過。
	//
	// 超過時 Next.js 不回 413，而是把內容截斷後交給路由，路由再因為格式錯誤回 400。
	// 這裡改成直接回 413，截斷的內容不會進到處理函式。
	maxBody = 10 << 20
	// openBody 給不必登入的端點。它們的內容只有幾個欄位，沒有登入的人不能用大量內容占用記憶體。
	openBody = 64 << 10
	// maxDrain 比最大的備份檔再多一點。
	maxDrain = 202 << 20
)

// ownLimit 是自己邊收邊檢查大小的端點，登入檢查通過才開始收。
// 備份檔可以超過 10 MiB，Next.js 會把它截斷，所以匯得出來卻還原不回去。
var ownLimit = set("/api/database/import", "/api/account/data-bundle")

// bearerPaths 不需要登入 Cookie，但會先檢查憑證才讀內容，內容也可能比較大。
var bearerPaths = set("/api/mcp", "/api/app/notification-capture/parse")

// bodyLimit 是先讀進記憶體的上限，0 代表交給處理函式自己讀。
func bodyLimit(path string) int64 {
	switch {
	case unproxied(path), ownLimit[path]: // /monitoring 的上限是 20 MiB
		return 0
	case bearerPaths[path], strings.HasPrefix(path, "/api/v1/"):
		return maxBody
	case publicPaths[path], hasAnyPrefix(path, publicPrefixes):
		return openBody
	}
	return maxBody
}

const (
	maxContainers = 150_000   // 最大的匯入檔約有 9 萬列
	maxValues     = 2_000_000 // 逗號的數量，大約等於欄位總數
)

// heavy 回答 JSON 解析後會不會占用過多記憶體。{} 只有 2 個字元，解析成物件要好幾百個位元組，
// 不限制的話，登入的人用 10 MiB 就能占用 600 MB。不是 JSON 的內容（例如上傳的照片）不檢查。
func heavy(b []byte) bool {
	b = bytes.TrimLeft(bytes.TrimPrefix(b, []byte("\ufeff")), " \t\r\n")
	if len(b) == 0 || b[0] != '{' && b[0] != '[' {
		return false
	}
	containers, values, quoted := 0, 0, false
	for i := 0; i < len(b); i++ {
		switch c := b[i]; {
		case quoted && c == '\\':
			i++
		case c == '"':
			quoted = !quoted
		case quoted:
		case c == '{', c == '[':
			containers++
		case c == ',':
			values++
		}
	}
	return containers > maxContainers || values > maxValues
}

// bodyTimeout 是收完請求內容的期限，與 Node 的 requestTimeout 相同。
// 沒有期限的話，只送標頭不送內容的連線會永遠留著，不必登入就能一直累積。
var bodyTimeout = 5 * time.Minute // 測試會改短

// timedBody 是有收取期限的請求內容，見 timeBody。
type timedBody struct {
	io.ReadCloser
	c       *http.ResponseController
	expired atomic.Bool // 期限到了還沒收完。轉送時由另一個 goroutine 讀取
	// idle 與 until 由 AllowSlowUpload 設定。
	idle  time.Duration
	until time.Time
}

// AllowSlowUpload 放寬收取內容的期限，給登入檢查通過、要收很大檔案的端點使用。
//
// 最多收 total，但超過 idle 沒有收到任何內容就停止，斷線的手機才不會占著位置。
// 期限到了，讀取會得到 os.ErrDeadlineExceeded。
func AllowSlowUpload(r *http.Request, idle, total time.Duration) {
	if b, ok := r.Body.(*timedBody); ok {
		b.idle, b.until = idle, time.Now().Add(total)
	}
}

func (b *timedBody) Read(p []byte) (int, error) {
	if b.expired.Load() { // 不能再等一次，否則使用者要多等一個期限才收得到回應
		return 0, os.ErrDeadlineExceeded
	}
	if b.idle > 0 {
		next := time.Now().Add(b.idle)
		if next.After(b.until) {
			next = b.until
		}
		_ = b.c.SetReadDeadline(next)
	}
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
	limit := bodyLimit(r.URL.EscapedPath())
	if limit == 0 {
		return true
	}
	if r.ContentLength <= limit {
		b, err := io.ReadAll(io.LimitReader(r.Body, limit+1))
		if errors.Is(err, os.ErrDeadlineExceeded) {
			slowBody(w)
			return false
		}
		if err != nil {
			_ = failure(http.StatusBadRequest, `{"error":"無效的請求內容"}`).send(w)
			return false
		}
		if int64(len(b)) <= limit && !heavy(b) {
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

// drain 讀掉自己檢查大小的端點沒有讀完的內容，理由和 reject 相同。例如沒有權限時，備份檔還在上傳。
func drain(r *http.Request) {
	if r.Body != nil && ownLimit[r.URL.EscapedPath()] {
		_, _ = io.CopyN(io.Discard, r.Body, maxDrain)
	}
}
