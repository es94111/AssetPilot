package httpapi

import (
	"net/http"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/textx"
)

// Node 收到重複的這些標頭時只留第一個，其他標頭會用逗號接起來。
var firstOnly = map[string]bool{
	"Age": true, "Authorization": true, "Content-Length": true, "Content-Type": true, "Etag": true,
	"Expires": true, "From": true, "If-Modified-Since": true, "If-Unmodified-Since": true,
	"Last-Modified": true, "Location": true, "Max-Forwards": true, "Proxy-Authorization": true,
	"Referer": true, "Retry-After": true, "Server": true, "User-Agent": true,
}

// Header 對應 request.headers.get(name) || ""，要判斷權限或存進資料庫的標頭都從這裡讀。
//
// 標準庫的 Get 只取第一個值，會放行夾帶兩個值的請求。原始位元組照 Node 以 Latin-1 解讀，
// 結果一定是合法的 UTF-8，PostgreSQL 不會拒絕。Host 在 r.Host，Cookie 用 auth.CookieToken。
func Header(h http.Header, name string) string {
	values := h.Values(name)
	if len(values) > 1 && firstOnly[http.CanonicalHeaderKey(name)] {
		values = values[:1]
	}
	return textx.FromLatin1(strings.Join(values, ", "))
}
