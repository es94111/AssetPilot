package apitoken

import (
	"bytes"
	"cmp"
	"encoding/json/jsontext"
	"encoding/json/v2"
	"io"
	"mime"
	"net/http"
	"slices"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// BindLedger 只登記明列的「方法＋路徑＋處理函式」，不接受用戶指定站內 URL。
// 網頁與 Token 共用領域規則和鎖。登入、額度、成員資格與稽核仍走 Token 的 Guard。
// 路徑用不同前綴，避免同一路由同時接受 Cookie 與 Token。
func BindLedger(rt *httpapi.Router, d *core.Deps, pattern string, next access.Handler, scopes ...Scope) {
	method, suffix, ok := strings.Cut(pattern, " /api/")
	write := method != http.MethodGet
	if !ok || !d.Ledger.IsDataPath("/api/"+suffix) || len(scopes) == 0 || write != httpapi.IsWriteScope(string(limitScope(scopes))) {
		panic("未指定正確的帳本及讀寫權限：" + pattern)
	}
	for _, scope := range scopes {
		if !HasScope(Scopes(), scope) {
			panic("未登記的 Token 權限：" + string(scope))
		}
	}
	s := From(d)
	handler := s.Guard(func(r *http.Request, t Token) (*httpapi.Response, error) {
		if err := checkSelection(r); err != nil {
			return nil, err
		}
		if suffix == "stock-performance" && !HasScope(t.Scopes, ExportRead) {
			if f := QueryValues(r, "format"); len(f) > 0 && (strings.EqualFold(f[0], "csv") || strings.EqualFold(f[0], "xlsx")) {
				return nil, Reject(http.StatusForbidden, "InsufficientScope", "此 API Token 缺少必要權限範圍：exports:read")
			}
		}
		scope, err := s.Ledger(r, t, nil, write)
		if err != nil {
			return nil, err
		}
		id := t.Identity()
		id.OwnerID, id.Timezone = scope.OwnerID, scope.Timezone
		id.Ledger = &auth.LedgerAccess{ID: scope.LedgerID, Role: scope.Role, Shared: scope.Shared}
		if !scope.Shared {
			user, err := dbq.New(d.Store.Pool).ApiTokenUser(r.Context(), t.UserID)
			if err != nil {
				return nil, err
			}
			id.Timezone = usertime.Taipei
			if user.Timezone != nil {
				id.Timezone = cmp.Or(*user.Timezone, usertime.Taipei)
			}
		}
		if write {
			if err := validateLedgerBody(r, suffix); err != nil {
				return nil, err
			}
		}
		// Token 呼叫不使用任何瀏覽器偏好 Cookie。
		clean := r.Clone(r.Context())
		clean.Header.Del("Cookie")
		clean.Header.Del("Authorization")
		return next(clean, id)
	}, scopes...)
	rt.API("v1", method+" /api/v1/ledger/"+suffix, func(r *http.Request) (*httpapi.Response, error) {
		resp, err := httpapi.Call(handler, r)
		// 多個請求可能收到同一個預先建立的錯誤，不能修改原回應或共用標頭。
		result := *httpapi.Settle(d.Log, r, resp, err)
		result.Header = result.Header.Clone()
		if result.Header == nil {
			result.Header = make(http.Header)
		}
		result.Header.Set("Cache-Control", "no-store")
		result.Cookies = nil
		return &result, nil
	})
}

// completeBodies 是整筆覆寫的修改：沒有送的欄位會清空或改回預設值，伺服器照樣回 200。
// 網頁的表單一定會送出全部欄位，程式和 AI 卻常常只送想改的那一個。所以這裡要求每個欄位都明確寫出來，不需要的送 null。
// tools/ledger_contract.py 由這份清單產生 OpenAPI 和 MCP 工具的必填欄位，每一項要寫在同一行。
var completeBodies = map[string][]string{
	"budgets/{id}":            {"amount", "yearMonth", "categoryId"},
	"goals/{id}":              {"name", "targetAmount", "targetDate", "accountId", "categoryId"},
	"recurring/{id}":          {"amount", "currency", "fxRate", "fxFee", "categoryId", "accountId", "frequency", "startDate", "note"},
	"repayment-plans/{id}":    {"name", "principal", "annualRatePercent", "periods", "startDate", "accountId"},
	"stock-dividends/{id}":    {"date", "cashDividend", "stockDividendShares", "accountId", "note"},
	"stock-recurring/{id}":    {"stockId", "amount", "frequency", "startDate", "accountId", "note"},
	"stock-transactions/{id}": {"date", "type", "shares", "price", "fee", "tax", "note"},
	"transactions/{txId}":     {"type", "date", "originalAmount", "currency", "fxRate", "categoryId", "accountId", "note", "excludeFromStats"},
}

// 一律在標頭或網址選擇帳本。重複、相互矛盾或空白都應拒絕，不能默默改用個人帳本。
func checkSelection(r *http.Request) error {
	h, q := r.Header.Values("X-Ledger-Id"), QueryValues(r, "ledgerId")
	for _, values := range [][]string{h, q} {
		if len(values) > 1 || len(values) == 1 && (jsin.Trim(values[0]) == "" || strings.Contains(values[0], ",")) {
			return Reject(400, "ValidationError", "帳本識別碼無效")
		}
	}
	if len(h) == 1 && len(q) == 1 && h[0] != q[0] {
		return Reject(400, "ValidationError", "帳本識別碼不一致")
	}
	return nil
}

func validateLedgerBody(r *http.Request, suffix string) error {
	if suffix == "transactions/{txId}/attachments" && r.Method == http.MethodPost {
		if media, _, _ := mime.ParseMediaType(r.Header.Get("Content-Type")); media != "multipart/form-data" {
			return Reject(415, "ValidationError", "請以 multipart/form-data 上傳照片")
		}
		return nil
	}
	limit := int64(maxBody)
	if strings.HasSuffix(suffix, "/import") || suffix == "transactions/receipt-ocr" {
		limit = 10 << 20
	}
	raw, err := io.ReadAll(io.LimitReader(r.Body, limit+1))
	if err != nil {
		return Reject(400, "ValidationError", "讀取內容失敗")
	}
	if int64(len(raw)) > limit {
		return Reject(413, "PayloadTooLarge", "請求內容過大")
	}
	r.Body = io.NopCloser(bytes.NewReader(raw))
	var complete []string
	if r.Method == http.MethodPut {
		complete = completeBodies[suffix]
	}
	if len(raw) == 0 && suffix != "exchange-rates/settings" && complete == nil {
		return nil
	}
	if ct := r.Header.Get("Content-Type"); ct != "" {
		if media, _, err := mime.ParseMediaType(ct); err != nil || media != "application/json" {
			return Reject(415, "ValidationError", "請使用 application/json")
		}
	}
	var body map[string]jsontext.Value
	if json.Unmarshal(raw, &body) != nil || body == nil {
		return Reject(400, "ValidationError", "請提供沒有重複欄位的 JSON 物件")
	}
	if suffix == "exchange-rates/settings" {
		if kind := body["autoUpdate"].Kind(); kind != 't' && kind != 'f' {
			return Reject(400, "ValidationError", "請提供布林值 autoUpdate")
		}
	}
	for key := range body {
		if strings.EqualFold(key, "ledgerId") {
			return Reject(400, "ValidationError", "請用 X-Ledger-Id 或網址的 ledgerId 指定帳本")
		}
	}
	missing := slices.DeleteFunc(slices.Clone(complete), func(key string) bool { _, sent := body[key]; return sent })
	if len(missing) > 0 {
		return Reject(400, "ValidationError", "這個修改會覆寫整筆資料，請先查詢原本的內容，再把所有欄位一起送出，不需要的送 null。缺少 "+strings.Join(missing, "、"))
	}
	return nil
}
