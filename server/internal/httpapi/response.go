package httpapi

import (
	"encoding/json/jsontext"
	"encoding/json/v2"
	"fmt"
	"net/http"
)

// Response 是已經算好、還沒送出的回應。
//
// 處理函式一律回傳 Response，不直接寫 http.ResponseWriter。外層才能先寫完稽核
// 再送出（和 Node 的順序相同），從資料庫交易裡回傳錯誤時也能先還原再回應。
type Response struct {
	Status  int
	Header  http.Header
	Cookies []*http.Cookie
	Body    []byte
	// Stream 用於很大的下載檔，設定後忽略 Body。執行時狀態碼和標頭已經送出，
	// 所有檢查都要在回傳 Response 之前完成。
	Stream func(http.ResponseWriter) error
}

// JSON 對應 NextResponse.json(body, { status })。空的 slice 會輸出 []，nil 也是。
// 需要 null 時請用指標或 any(nil)。
func JSON(status int, body any) (*Response, error) {
	b, err := json.Marshal(body, jsontext.AllowInvalidUTF8(true), json.Deterministic(true))
	if err != nil {
		return nil, fmt.Errorf("產生 JSON 回應: %w", err)
	}
	return Bytes(status, "application/json", b), nil
}

// Bytes 送出現成的內容，例如 CSV、Excel 或圖片。
func Bytes(status int, contentType string, body []byte) *Response {
	return &Response{Status: status, Header: http.Header{"Content-Type": {contentType}}, Body: body}
}

// Empty 對應 new NextResponse(null, { status })，沒有本文也沒有 Content-Type。
func Empty(status int) *Response { return &Response{Status: status, Header: http.Header{}} }

func (r *Response) send(w http.ResponseWriter) error {
	for name, values := range r.Header {
		w.Header()[http.CanonicalHeaderKey(name)] = values
	}
	for _, c := range r.Cookies {
		http.SetCookie(w, c)
	}
	w.WriteHeader(r.Status)
	if r.Stream != nil {
		return r.Stream(w)
	}
	if len(r.Body) == 0 {
		return nil
	}
	// nosemgrep: go.lang.security.audit.xss.no-direct-write-to-responsewriter.no-direct-write-to-responsewriter -- 內容類型由 JSON 或呼叫端明確指定，HTML 頁面另用 html/template
	_, err := w.Write(r.Body)
	return err
}
