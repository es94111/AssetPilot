package jsin

import (
	"bytes"
	"encoding/json"
	"errors"
	"io"
	"net/http"
)

// ErrTooLarge 是 ReadLimited 的內容超過上限。
var ErrTooLarge = errors.New("請求內容超過上限")

// ReadLimited 對應 readJsonBodyWithLimit，內容可以是任何 JSON，null 回傳 nil。
// 超過 limit 個位元組時回傳 ErrTooLarge，不是 JSON 或沒有內容時回傳其他錯誤。
func ReadLimited(r *http.Request, limit int64) (any, error) {
	if r.ContentLength > limit {
		return nil, ErrTooLarge
	}
	b, err := io.ReadAll(io.LimitReader(r.Body, limit+1))
	if _, over := errors.AsType[*http.MaxBytesError](err); over || int64(len(b)) > limit {
		return nil, ErrTooLarge
	}
	if err != nil {
		return nil, err
	}
	var v any
	err = json.Unmarshal(bytes.TrimPrefix(b, []byte("\ufeff")), &v) // TextDecoder 會去掉 BOM
	return v, err
}
