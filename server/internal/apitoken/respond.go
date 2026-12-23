package apitoken

import (
	"errors"
	"net/http"

	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ledger"
)

// Error 對應 ApiTokenError，Webhook 的輸入錯誤也用這個型別。
type Error struct {
	Message string
	Status  int
	Code    string
}

func (e *Error) Error() string { return e.Message }

// Invalid 對應 new ApiTokenError(message)：400 ValidationError。
func Invalid(message string) *Error {
	return &Error{Message: message, Status: http.StatusBadRequest, Code: "ValidationError"}
}

// Reject 轉成站內 /api/user 的回應，不帶 Cache-Control。
// /api/v1 改用套件層級的 Reject(e.Status, e.Code, e.Message)。
func (e *Error) Reject() error {
	return httpapi.RejectBody(e.Status, failure{e.Message, e.Code})
}

type failure struct {
	Error string `json:"error"`
	Code  string `json:"code"`
}

// JSON 對應 jsonNoStore。/api/v1 的回應都不能被共用快取保存。
func JSON(status int, body any) (*httpapi.Response, error) {
	resp, err := httpapi.JSON(status, body)
	if err != nil {
		return nil, err
	}
	resp.Header.Set("Cache-Control", "no-store")
	return resp, nil
}

// Reject 對應 jsonNoStore({ error, code }, { status })。
func Reject(status int, code, message string) error {
	return RejectBody(status, failure{message, code})
}

// RejectBody 用於 error 與 code 以外還有其他欄位的 /api/v1 錯誤，例如 field。
func RejectBody(status int, body any) error {
	resp, err := JSON(status, body)
	if err != nil {
		return err
	}
	return &httpapi.RejectError{Response: resp}
}

// LedgerError 對應 ledgerScopeError，把 ledger.ResolveScope 的錯誤轉成回應。
// 不區分「不存在」與「不是成員」，才不會洩漏別人的帳本。其他錯誤原樣回傳。
func LedgerError(err error) error {
	switch {
	case errors.Is(err, ledger.ErrReadOnly):
		return Reject(http.StatusForbidden, "Forbidden", "此帳本為唯讀，無法修改資料")
	case errors.Is(err, ledger.ErrNotMember), errors.Is(err, ledger.ErrNotFound):
		return Reject(http.StatusNotFound, "NotFound", "找不到帳本或沒有存取權")
	}
	return err
}
