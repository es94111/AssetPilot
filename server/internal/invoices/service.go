package invoices

import (
	"context"
	"errors"
	"net/http"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
)

// Service 處理發票的請求，對應 lib/invoiceRoutes.ts。網頁登入和 API Token 共用。
//
// 這裡不檢查登入。呼叫前先完成身分檢查、CanUsePersonalInvoices 與本文讀取（64 KiB 上限）。
// ownerID 是通過檢查的使用者，body 是解析後的 JSON 物件，沒有本文時傳空的 map。
// 成功的回應與拒絕時的錯誤都帶有 Cache-Control: no-store，直接回傳即可。
type Service struct{ d *core.Deps }

// From 回傳整個程式共用的一份，兩種登入方式才會共用「同步進行中」的狀態。
func From(d *core.Deps) *Service { return core.Shared(d, newService) }

func newService(d *core.Deps) *Service { return &Service{d: d} }

// Error 對應 InvoiceError 的回應：{ error, code }，並禁止快取。
func Error(status int, code, message string) error {
	resp, err := httpapi.JSON(status, struct {
		Error string `json:"error"`
		Code  string `json:"code"`
	}{message, code})
	if err != nil {
		return err
	}
	resp.Header.Set("Cache-Control", "no-store")
	return &httpapi.RejectError{Response: resp}
}

// Invalid 對應 new InvoiceError(message)：400 ValidationError。
func Invalid(message string) error { return Error(http.StatusBadRequest, "ValidationError", message) }

// PersonalLedgerRequired 是 CanUsePersonalInvoices 不成立時的 403。
func PersonalLedgerRequired() error {
	return Error(http.StatusForbidden, "PersonalLedgerRequired", "請切換到個人帳本使用發票功能")
}

var errTODO = errors.New("尚未完成")

// List 對應 invoiceListResponse，從網址讀取 bindingStatus、page、limit。
func (s *Service) List(r *http.Request, ownerID string) (*httpapi.Response, error) {
	return nil, errTODO
}

// Detail 對應 invoiceDetailResponse。
func (s *Service) Detail(r *http.Request, ownerID, invoiceID string) (*httpapi.Response, error) {
	return nil, errTODO
}

// Candidate 是可以綁定到發票的支出。公開 API 不輸出 AccountName。
type Candidate struct {
	ID          string  `json:"id"`
	Date        string  `json:"date"`
	Amount      float64 `json:"amount"`
	Note        string  `json:"note"`
	AccountName string  `json:"accountName"`
}

// Candidates 對應 readInvoiceCandidates，從網址讀取 date。沒有結果時回傳空清單，不是 nil。
func (s *Service) Candidates(r *http.Request, ownerID, invoiceID string) ([]Candidate, error) {
	return nil, errTODO
}

// Change 對應 changeInvoiceResponse：綁定、品項分類、分攤設定三選一。
func (s *Service) Change(r *http.Request, ownerID, invoiceID string, body map[string]any) (*httpapi.Response, error) {
	return nil, errTODO
}

// Settings 對應 invoiceSettingsResponse。
func (s *Service) Settings(r *http.Request, ownerID string) (*httpapi.Response, error) {
	return nil, errTODO
}

// SaveSettings 對應 saveInvoiceSettingsResponse。有傳連線金鑰時，會先向發票存摺確認有效。
func (s *Service) SaveSettings(r *http.Request, ownerID string, body map[string]any) (*httpapi.Response, error) {
	return nil, errTODO
}

// Disconnect 對應 disconnectInvoiceResponse，已匯入的發票會保留。
func (s *Service) Disconnect(r *http.Request, ownerID string) (*httpapi.Response, error) {
	return nil, errTODO
}

// Sync 對應 invoiceSyncResponse。
func (s *Service) Sync(r *http.Request, ownerID string, body map[string]any) (*httpapi.Response, error) {
	return nil, errTODO
}

// RetryMatches 對應 startInvoiceMatchScheduler 每 10 秒執行一次的工作：補做因為交易正被修改而略過的配對。
// 沒有把 invoice-match 交給 Go 時直接返回。失敗只寫紀錄，下一次會再試。
func (s *Service) RetryMatches(ctx context.Context) {}
