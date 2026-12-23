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
	return &out
}

func compressible(contentType string) bool {
	kind, _, _ := strings.Cut(contentType, ";")
	kind = strings.ToLower(strings.TrimSpace(kind))
	return strings.HasPrefix(kind, "text/") || kind == "application/json" || strings.HasSuffix(kind, "+json") || kind == "application/xml"
}

func acceptsGzip(accept string) bool {
	for item := range strings.SplitSeq(accept, ",") {
		name, params, _ := strings.Cut(item, ";")
		if name = strings.ToLower(strings.TrimSpace(name)); name != "gzip" && name != "*" {
			continue
		}
		q := strings.ReplaceAll(strings.ToLower(params), " ", "")
		return q != "q=0" && q != "q=0.0" && q != "q=0.00" && q != "q=0.000"
	}
	return false
}
