package httpapi

import (
	"bytes"
	"compress/gzip"
	"net/http"
	"strings"
)

// compressMin 與 Next.js 使用的 compression 套件相同，太小的內容壓縮後不會變小。
const compressMin = 1024

// compress 用 gzip 縮小 JSON、CSV 等文字內容，與 Next.js 的 compress 設定相同。
// 正式環境的 nginx 沒有開啟壓縮，交易清單這類大型回應不壓縮會明顯變慢。
func compress(r *http.Request, resp *Response) *Response {
	if resp.Stream != nil || len(resp.Body) < compressMin || resp.Header.Get("Content-Encoding") != "" || !compressible(resp.Header.Get("Content-Type")) {
		return resp
	}
	out := *resp
	out.Header = resp.Header.Clone()
	out.Header.Add("Vary", "Accept-Encoding")
	if !acceptsGzip(Header(r.Header, "Accept-Encoding")) {
		return &out
	}
	var b bytes.Buffer
	zw := gzip.NewWriter(&b)
	_, _ = zw.Write(resp.Body) // 寫進記憶體不會失敗
	_ = zw.Close()
	out.Body = b.Bytes()
	out.Header.Set("Content-Encoding", "gzip")
	out.Header.Del("Content-Length") // 處理函式寫的是壓縮前的長度
	return &out
}

func compressible(contentType string) bool {
	kind, _, _ := strings.Cut(contentType, ";")
	kind = strings.ToLower(strings.TrimSpace(kind))
	return strings.HasPrefix(kind, "text/") || kind == "application/json" || strings.HasSuffix(kind, "+json") || kind == "application/xml"
}

// AcceptsGzip 回答瀏覽器能不能收 gzip，給自己壓縮內容的 web 套件使用。
func AcceptsGzip(r *http.Request) bool { return acceptsGzip(Header(r.Header, "Accept-Encoding")) }

// acceptsGzip 以明確寫出的 gzip 為準，沒寫才看 *。
func acceptsGzip(accept string) bool {
	other := false
	for item := range strings.SplitSeq(accept, ",") {
		name, params, _ := strings.Cut(item, ";")
		q := strings.ReplaceAll(strings.ToLower(params), " ", "")
		ok := q != "q=0" && q != "q=0.0" && q != "q=0.00" && q != "q=0.000"
		switch strings.ToLower(strings.TrimSpace(name)) {
		case "gzip":
			return ok
		case "*":
			other = ok
		}
	}
	return other
}
