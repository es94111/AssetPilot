package routes

import (
	"encoding/json/v2"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/pb33f/libopenapi"
	validator "github.com/pb33f/libopenapi-validator"
	"github.com/pb33f/libopenapi-validator/config"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
)

// 同一路徑的讀寫格式不同。用處理函式會送出的 JSON 核對契約，也確認漏欄位時驗證會失敗。
func TestV1DocumentedResponses(t *testing.T) {
	source, err := os.ReadFile(filepath.Join("..", "..", "..", "asset_openapi.yaml"))
	if err != nil {
		t.Fatal(err)
	}
	doc, err := libopenapi.NewDocument(source)
	if err != nil {
		t.Fatal(err)
	}
	check, issues := validator.NewValidator(doc, config.WithStandardBodyDecoders())
	if len(issues) != 0 || check == nil {
		t.Fatalf("無法建立 OpenAPI 驗證器：%v", issues)
	}
	defer check.Release()

	scopes, err := json.Marshal(apitoken.Scopes())
	if err != nil {
		t.Fatal(err)
	}
	me := `{"user":{"id":"u","email":"user@example.com","displayName":null,"timezone":"Asia/Taipei"},"token":{"id":"a","name":"test","scopes":` + string(scopes) + `}}`
	const created = `{"transaction":{"id":"t","type":"expense","amount":120,"currency":"TWD","date":"2026-11-20","categoryId":null,"accountId":null,"note":"午餐","excludeFromStats":false}}`
	const tag = `{"id":"tag","name":"出差","color":"#94a3b8","isActive":true}`
	for _, tc := range []struct {
		method, path string
		status       int
		body         string
		valid        bool
	}{
		{"GET", "/me", 200, me, true}, // 新增權限也要同步更新 V1Me
		{"GET", "/ledger/budgets/one", 200, `{"id":"one","categoryId":null,"yearMonth":"2030-01","amount":321,"createdAt":1,"updatedAt":1}`, true},
		{"GET", "/ledger/budgets/one", 200, `{"id":"one"}`, false},
		{"GET", "/ledger/categories/c", 200, `{"parentId":""}`, false},
		{"GET", "/ledger/imports/progress", 200, `{"active":false}`, true},
		{"GET", "/ledger/tags/stats", 200, `{"mode":"all","note":"","combined":{"count":1,"expense":5,"income":0},"perTag":[{"tagId":"a","count":1,"expense":5,"income":0}],"crossAnalysis":[]}`, true},
		{"GET", "/ledger/tags/stats", 200, `{"mode":"all","note":""}`, false},
		{"POST", "/transactions", 201, created, true},
		{"GET", "/transactions/t", 200, created, false}, // 查詢一定有 originalAmount 與 updatedAt
		{"POST", "/accounts", 400, `{"error":"指定的銀行帳戶不存在"}`, true},
		{"DELETE", "/accounts/a", 409, `{"error":"請重新整理","code":"OptimisticLockConflict","serverUpdatedAt":42}`, true},
		{"DELETE", "/accounts/a", 422, `{"error":"仍有交易","code":"AccountInUse","referenceCount":2}`, true},
		{"DELETE", "/accounts/a", 422, `{"error":"仍有交易","code":"AccountInUse"}`, false},
		{"DELETE", "/categories/c", 400, `{"error":"子分類已有交易紀錄，父分類不可刪除"}`, true},
		{"GET", "/tags", 200, `{"tags":[` + tag + `]}`, false}, // 清單有 usageCount，寫入回應沒有
		{"PATCH", "/tags/tag", 200, `{"tag":` + tag + `}`, true},
		{"PATCH", "/tags/tag", 409, `{"error":"標籤名稱已存在","code":"TagNameDuplicate"}`, true},
		{"POST", "/webhooks", 413, `{"error":"請求內容過大","code":"PayloadTooLarge"}`, true},
		{"POST", "/webhooks", 413, `{"error":"請求內容過大"}`, true}, // 全站的本文限制早於 Token 檢查
		{"POST", "/webhooks", 413, `{"error":"請求內容過大","code":"ValidationError"}`, false},
		{"POST", "/webhooks", 500, `{"error":"加密設定錯誤","code":"EncryptionKeyMissing"}`, true},
		{"GET", "/webhooks/deliveries", 200, `{"deliveries":[{"id":"d","subscriptionId":"s","eventType":"transaction.created","status":"pending","attempts":0}]}`, false},
	} {
		req := httptest.NewRequest(tc.method, "/api/v1"+tc.path, nil)
		resp := &http.Response{
			StatusCode: tc.status,
			Header:     http.Header{"Content-Type": {"application/json"}},
			Body:       io.NopCloser(strings.NewReader(tc.body)),
		}
		ok, failures := check.ValidateHttpResponse(req, resp)
		if (ok && len(failures) == 0) != tc.valid {
			t.Errorf("%s %s %d 應符合契約=%t，驗證錯誤=%v", tc.method, tc.path, tc.status, tc.valid, failures)
		}
	}
}
