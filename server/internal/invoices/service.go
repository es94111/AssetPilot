package invoices

import (
	"net/http"
	"sync"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/textx"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// Service 處理發票的請求，對應 lib/invoiceRoutes.ts。網頁登入和 API Token 共用。
//
// 這裡不檢查登入。呼叫前先完成身分檢查、CanUsePersonalInvoices 與本文讀取（64 KiB 上限）。
// ownerID 是通過檢查的使用者，body 是解析後的 JSON 物件，沒有本文時傳空的 map。
// 成功的回應與拒絕時的錯誤都帶有 Cache-Control: no-store，直接回傳即可。
type Service struct {
	d *core.Deps

	mu sync.Mutex
	// syncing 是正在同步的使用者。同步結束就刪除，筆數不會超過處理中的請求。
	syncing map[string]bool
}

// From 回傳整個程式共用的一份，兩種登入方式才會共用「同步進行中」的狀態。
func From(d *core.Deps) *Service { return core.Shared(d, newService) }

func newService(d *core.Deps) *Service { return &Service{d: d, syncing: map[string]bool{}} }

// Error 對應 InvoiceError 的回應：{ error, code }，並禁止快取。
func Error(status int, code, message string) error { return apitoken.Reject(status, code, message) }

// Invalid 對應 new InvoiceError(message)：400 ValidationError。
func Invalid(message string) error { return Error(http.StatusBadRequest, "ValidationError", message) }

// PersonalLedgerRequired 是 CanUsePersonalInvoices 不成立時的 403。
func PersonalLedgerRequired() error {
	return Error(http.StatusForbidden, "PersonalLedgerRequired", "請切換到個人帳本使用發票功能")
}

// List 對應 invoiceListResponse，從網址讀取 bindingStatus、page、limit。
func (s *Service) List(r *http.Request, ownerID string) (*httpapi.Response, error) {
	status := ""
	if v := apitoken.QueryValues(r, "bindingStatus"); len(v) > 0 {
		if status = v[0]; status != "linked" && status != "unlinked" {
			return nil, Invalid("綁定狀態無效")
		}
	}
	page, pageOK := intParam(r, "page", 1, 100000)
	limit, limitOK := intParam(r, "limit", 30, 100)
	if !pageOK || !limitOK {
		return nil, Invalid("頁碼或每頁筆數無效")
	}
	out, err := s.list(r.Context(), ownerID, status, page, limit)
	if err != nil {
		return nil, err
	}
	return apitoken.JSON(http.StatusOK, out)
}

func intParam(r *http.Request, name string, fallback, most int) (int, bool) {
	v := apitoken.QueryValues(r, name)
	if len(v) == 0 {
		return fallback, true
	}
	n := jsin.Number(v[0])
	if !twdAmount(n) || n < 1 || n > float64(most) {
		return 0, false
	}
	return int(n), true
}

// Detail 對應 invoiceDetailResponse。
func (s *Service) Detail(r *http.Request, ownerID, invoiceID string) (*httpapi.Response, error) {
	return s.respondDetail(r.Context(), ownerID, invoiceID)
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
	date := ""
	if v := apitoken.QueryValues(r, "date"); len(v) > 0 {
		if date = v[0]; !usertime.ValidDate(date) {
			return nil, Invalid("日期格式無效")
		}
	}
	return s.candidates(r.Context(), ownerID, invoiceID, date)
}

func hasAny(body map[string]any, keys ...string) int {
	for _, key := range keys {
		if _, ok := body[key]; ok {
			return 1
		}
	}
	return 0
}

// Change 對應 changeInvoiceResponse：綁定、不處理、品項分類、分攤設定四選一。
// 混在一起時拒絕，才不會默默漏掉沒有套用的欄位。
func (s *Service) Change(r *http.Request, ownerID, invoiceID string, body map[string]any) (*httpapi.Response, error) {
	binding, categories := hasAny(body, "transactionId"), hasAny(body, "itemCategories")
	ignoring := hasAny(body, "ignored")
	allocation := hasAny(body, "allocationMethod", "voucherAmount", "fullyVoucherCovered", "items")
	if binding+categories+allocation+ignoring > 1 {
		return nil, Invalid("請分開更新發票綁定、品項分類與分攤設定")
	}
	var err error
	switch {
	case categories == 1:
		edits, ok := parseCategories(body["itemCategories"])
		if !ok {
			return nil, Invalid("請確認品項分類")
		}
		err = s.categorize(r.Context(), ownerID, invoiceID, edits)
	case ignoring == 1:
		want, ok := body["ignored"].(bool)
		if !ok {
			return nil, Invalid("ignored 必須是 true 或 false")
		}
		err = s.setIgnored(r.Context(), ownerID, invoiceID, want)
	case binding == 1:
		id, ok := nullableID(body, "transactionId")
		if !ok {
			return nil, Invalid("交易編號無效")
		}
		err = s.bind(r.Context(), ownerID, invoiceID, id)
	default:
		var edit allocationEdit
		if edit, err = parseAllocation(body); err == nil {
			err = s.allocate(r.Context(), ownerID, invoiceID, edit)
		}
	}
	if err != nil {
		return nil, err
	}
	return s.respondDetail(r.Context(), ownerID, invoiceID)
}

// nullableID 讀取可以是 null 的識別碼。沒有這個欄位、空字串、超過 128 個字都無效。
func nullableID(body map[string]any, key string) (*string, bool) {
	v, ok := body[key]
	if v == nil {
		return nil, ok
	}
	id, ok := v.(string)
	return &id, ok && id != "" && textx.Len(id) <= 128
}

// nullableAmount 讀取可以是 null 的台幣金額。沒有這個欄位時無效。
func nullableAmount(body map[string]any, key string) (*int64, bool) {
	v, ok := body[key]
	if v == nil {
		return nil, ok
	}
	n, ok := v.(float64)
	if !ok || !twdAmount(n) {
		return nil, false
	}
	amount := int64(n)
	return &amount, true
}

func parseCategories(raw any) ([]itemEdit, bool) {
	rows, _ := raw.([]any)
	if len(rows) == 0 || len(rows) > 1000 {
		return nil, false
	}
	seen := map[string]bool{}
	edits := make([]itemEdit, len(rows))
	for i, v := range rows {
		fields, _ := v.(map[string]any)
		id, idOK := nullableID(fields, "id")
		category, categoryOK := nullableID(fields, "categoryId")
		if len(fields) != 2 || id == nil || !idOK || !categoryOK || seen[*id] {
			return nil, false
		}
		seen[*id] = true
		edits[i] = itemEdit{id: *id, categoryID: category}
	}
	return edits, true
}

func parseAllocation(body map[string]any) (allocationEdit, error) {
	method, _ := body["allocationMethod"].(string)
	rows, isList := body["items"].([]any)
	voucher, voucherOK := nullableAmount(body, "voucherAmount")
	e := allocationEdit{method: method, voucher: voucher, items: make([]itemEdit, len(rows))}
	coveredOK := true
	if v, sent := body["fullyVoucherCovered"]; sent {
		covered, ok := v.(bool)
		e.covered, coveredOK = &covered, ok
	}
	if !allocationMethod(method) || !isList || !voucherOK || !coveredOK {
		return e, Invalid("分攤方式、品項或禮券金額無效")
	}
	for i, v := range rows {
		fields, _ := v.(map[string]any)
		id, idOK := fields["id"].(string)
		category, categoryOK := nullableID(fields, "categoryId")
		amount, amountOK := nullableAmount(fields, "manualAmount")
		if !idOK || !categoryOK || !amountOK {
			return e, Invalid("請確認品項分類與分攤金額")
		}
		e.items[i] = itemEdit{id, category, amount}
	}
	return e, nil
}

// Settings 對應 invoiceSettingsResponse。
func (s *Service) Settings(r *http.Request, ownerID string) (*httpapi.Response, error) {
	return s.respondSettings(r.Context(), ownerID)
}

// SaveSettings 對應 saveInvoiceSettingsResponse。有傳連線金鑰時，會先向發票存摺確認有效。
func (s *Service) SaveSettings(r *http.Request, ownerID string, body map[string]any) (*httpapi.Response, error) {
	method, _ := body["allocationMethod"].(string)
	raw, sent := body["token"]
	token, isText := raw.(string)
	if !allocationMethod(method) || (sent && !isText) {
		return nil, Invalid("分攤方式或連線金鑰無效")
	}
	var replacement *string
	if sent {
		token = jsin.Trim(token)
		replacement = &token
	}
	ctx, cancel := detached(r)
	defer cancel()
	if err := s.saveSettings(ctx, ownerID, method, replacement); err != nil {
		return nil, err
	}
	return s.respondSettings(ctx, ownerID)
}

// Disconnect 對應 disconnectInvoiceResponse，已匯入的發票會保留。
func (s *Service) Disconnect(r *http.Request, ownerID string) (*httpapi.Response, error) {
	if err := s.disconnect(r.Context(), ownerID); err != nil {
		return nil, err
	}
	return s.respondSettings(r.Context(), ownerID)
}

// Sync 對應 invoiceSyncResponse。
func (s *Service) Sync(r *http.Request, ownerID string, body map[string]any) (*httpapi.Response, error) {
	raw, sent := body["period"]
	period, _ := raw.(string)
	if sent && !validPeriod(period) {
		return nil, Invalid("請輸入有效的民國發票期別")
	}
	ctx, cancel := detached(r)
	defer cancel()
	out, err := s.sync(ctx, ownerID, period)
	if err != nil {
		return nil, err
	}
	return apitoken.JSON(http.StatusOK, out)
}
