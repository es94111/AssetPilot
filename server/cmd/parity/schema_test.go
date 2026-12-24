package main

import (
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"testing"

	"github.com/pb33f/libopenapi"
	"github.com/pb33f/libopenapi/orderedmap"
)

// An operation that only describes a status code never checks the response fields.
func TestResponseSchemas(t *testing.T) {
	spec, err := os.ReadFile("../../../asset_openapi.yaml")
	if err != nil {
		t.Fatal(err)
	}
	doc, err := libopenapi.NewDocument(spec)
	if err != nil {
		t.Fatal(err)
	}
	model, err := doc.BuildV3Model()
	if err != nil {
		t.Fatal(err)
	}
	for _, path := range model.Model.Paths.PathItems.FromOldest() {
		for _, op := range path.GetOperations().FromOldest() {
			for status, response := range op.Responses.Codes.FromOldest() {
				if status[0] != '2' && status[0] != '4' && status[0] != '5' {
					continue
				}
				// Token revocation returns 200 with an empty body, including for unknown tokens.
				// MCP 收到的只有通知時回 202，也沒有內容。
				if status == "204" || (op.OperationId == "createOauthRevoke" && status == "200") || (op.OperationId == "createMcp" && status == "202") {
					if orderedmap.Len(response.Content) != 0 {
						t.Errorf("%s %s should have no body", op.OperationId, status)
					}
					continue
				}
				if orderedmap.Len(response.Content) == 0 {
					t.Errorf("%s %s missing response content", op.OperationId, status)
					continue
				}
				for media, content := range response.Content.FromOldest() {
					if content.Schema == nil {
						t.Errorf("%s %s %s missing schema", op.OperationId, status, media)
						continue
					}
					if status[0] == '4' || status[0] == '5' {
						schema := content.Schema.Schema()
						if media != "application/json" || schema == nil || orderedmap.Len(schema.Properties) == 0 {
							t.Errorf("%s %s missing JSON error schema", op.OperationId, status)
							continue
						}
						key := "error"
						if op.OperationId == "createAppNotificationCaptureParse" {
							// A 429 can also come from the global limiter. Test both variants below.
							if status == "429" && len(schema.OneOf) == 2 {
								continue
							}
							key = "code"
						}
						if op.OperationId == "createMcp" && slices.Contains([]string{"400", "406", "413", "415"}, status) {
							// 通訊協定規定的格式：error 是帶有 code 與 message 的物件。
							inner := schema.Properties.GetOrZero("error").Schema()
							if !slices.Equal(schema.Required, []string{"jsonrpc", "error", "id"}) || !slices.Equal(inner.Required, []string{"code", "message"}) {
								t.Errorf("%s %s must be a JSON-RPC error", op.OperationId, status)
							}
							continue
						}
						field := schema.Properties.GetOrZero(key).Schema()
						if !slices.Contains(schema.Required, key) || field == nil || !slices.Equal(field.Type, []string{"string"}) {
							t.Errorf("%s %s must require a string %s", op.OperationId, status, key)
						}
					}
				}
			}
		}
	}
}

// Exercise response variants that cannot be inferred from a single request.
func TestResponseVariants(t *testing.T) {
	spec, err := os.ReadFile("../../../asset_openapi.yaml")
	if err != nil {
		t.Fatal(err)
	}
	check, err := newContract(spec)
	if err != nil {
		t.Fatal(err)
	}
	defer check.validator.Release()
	inspect := check.inspect("A")
	for _, tc := range []struct {
		method, path, body string
		status             int
		valid              bool
	}{
		{"GET", "/api/auth/me", `{}`, 401, false},
		{"POST", "/api/ledgers", `{"error":12}`, 400, false},
		{"POST", "/api/ledgers", `{"error":"invalid name"}`, 400, true},
		{"POST", "/api/account/recovery-codes", `{"error":"challenge expired","reauthRequired":true}`, 400, true},
		{"POST", "/api/account/recovery-codes", `{"error":"challenge expired"}`, 400, false},
		{"POST", "/api/account/recovery-codes", `{"error":"origin"}`, 403, true},
		{"POST", "/api/account/recovery-codes", `{"error":"no sign-in method","reauthRequired":false}`, 403, true},
		{"POST", "/api/account/recovery-codes", `{"error":"expired","reauthRequired":"yes"}`, 403, false},
		{"GET", "/api/repayment-plans/test", `{"error":"invalid schedule","code":"InvalidRepaymentSchedule"}`, 409, true},
		{"GET", "/api/repayment-plans/test", `{"error":"invalid schedule"}`, 409, false},
		{"POST", "/api/transactions/transfer", `{"error":"CrossCurrencyTransfer","message":"separate entries"}`, 422, true},
		{"POST", "/api/transactions/transfer", `{"error":"CrossCurrencyTransfer"}`, 422, false},
		{"POST", "/api/transfers", `{"error":"CrossCurrencyTransfer","message":"separate entries"}`, 422, true},
		{"POST", "/api/transfers", `{"error":"other","message":"separate entries"}`, 422, false},
		{"POST", "/api/transactions/test/restore-ai-note", `{"error":"conflict","code":"NotRestorable"}`, 409, true},
		{"POST", "/api/transactions/test/restore-ai-note", `{"error":"conflict","code":"NoteChanged"}`, 409, true},
		{"POST", "/api/transactions/test/restore-ai-note", `{"error":"conflict","code":"other"}`, 409, false},
		{"GET", "/api/twse/stock/0000", `{"error":"not found"}`, 404, false},
		{"GET", "/api/twse/stock/0000", `{"error":"upstream unavailable"}`, 500, true},
		{"GET", "/api/stocks/test/history", `{"error":false}`, 503, false},
		{"GET", "/api/v1/invoices", `{"error":"missing"}`, 401, false},
		{"GET", "/api/v1/invoices", `{"error":"auth","code":"Unauthorized"}`, 401, true},
		{"GET", "/api/v1/invoices", `{"error":"slow down","code":"RateLimited"}`, 429, true},
		{"GET", "/api/v1/invoices", `{"error":"slow down"}`, 429, true},
		{"GET", "/api/v1/invoices", `{"error":"slow down","code":"not a rate limit"}`, 429, false},
		{"PATCH", "/api/invoices/test", `{"error":"too large","code":"PayloadTooLarge"}`, 413, true},
		{"PATCH", "/api/v1/invoices/test", `{"error":"too large","code":"ValidationError"}`, 413, false},
		{"PUT", "/api/v1/invoices/settings", `{"error":"upstream unavailable"}`, 502, false},
		{"PUT", "/api/invoices/settings", `{"error":"upstream unavailable","code":"ProviderUnavailable"}`, 502, false},
		{"PUT", "/api/invoices/settings", `{"error":"upstream unavailable","code":"InvoiceProviderUnavailable"}`, 502, true},
		{"POST", "/api/app/notification-capture/parse", `{"code":"invalid_notice"}`, 400, true},
		{"POST", "/api/app/notification-capture/parse", `{"code":"capture_unauthorized"}`, 401, true},
		{"POST", "/api/app/notification-capture/parse", `{"error":"denied"}`, 401, false},
		{"POST", "/api/app/notification-capture/parse", `{"code":"invalid_notice"}`, 401, false},
		{"POST", "/api/app/notification-capture/parse", `{"code":"consent_required"}`, 409, true},
		{"POST", "/api/app/notification-capture/parse", `{"code":"invalid_notice"}`, 413, true},
		{"POST", "/api/app/notification-capture/parse", `{"error":"global limit"}`, 429, true},
		{"POST", "/api/app/notification-capture/parse", `{"code":"limited"}`, 429, true},
		{"POST", "/api/app/notification-capture/parse", `{}`, 429, false},
		{"POST", "/api/app/notification-capture/parse", `{"code":"limited","error":"unexpected"}`, 429, false},
		{"POST", "/api/app/notification-capture/parse", `{"code":"provider_unavailable"}`, 503, true},
		{"GET", "/api/config", "{}", 200, false},
		{"GET", "/api/sentry-config", `{"dsn":null,"environment":"test","tracesSampleRate":0}`, 200, true},
		{"GET", "/api/sentry-config", `{"dsn":null,"environment":"test","tracesSampleRate":"0"}`, 200, false},
		{"POST", "/api/ledgers/test/members", `{"id":"test","email":"a@example.test"}`, 201, false},
		{"POST", "/api/ledgers/test/members", `{"id":"test","email":"a@example.test","role":"viewer","token":"unexpected"}`, 201, false},
		{"GET", "/api/stock-transactions", "[]", 200, true},
		{"GET", "/api/stock-transactions", `[{"id":"t","stock_id":"s","type":"buy","date":"2026-11-01","shares":1,"price":30,"fee":1,"tax":0,"symbol":null,"stock_name":null,"currency":null,"market":null}]`, 200, true},
		{"GET", "/api/stock-transactions?page=1&pageSize=15", `{"data":[],"page":1,"total":0,"totalPages":0}`, 200, true},
		{"GET", "/api/stock-transactions", `[{"id":"only"}]`, 200, false},
		{"GET", "/api/stock-dividends", "[]", 200, true},
		{"GET", "/api/stock-dividends?page=1&pageSize=15", `{"data":[],"page":1,"total":0,"totalPages":0}`, 200, true},
		{"GET", "/api/stock-dividends?page=1&pageSize=15", `{"data":[],"page":1,"total":0}`, 200, false},
		{"GET", "/api/twse/stock/9999", `{"found":false}`, 200, true},
		{"GET", "/api/twse/stock/9999", `{"found":true}`, 200, false},
		{"POST", "/api/goals", `{"ok":true,"id":"goal"}`, 201, true},
		{"POST", "/api/goals", `{"ok":true}`, 201, false},
		{"GET", "/api/goals/goal", `{"ok":true,"id":"goal"}`, 200, false},
		{"GET", "/api/account/recovery-codes", `{"generated":false,"remaining":0,"total":0,"createdAt":null}`, 200, true},
		{"GET", "/api/account/recovery-codes", `{"generated":true,"remaining":1,"total":1,"createdAt":1,"codes":["unexpected"]}`, 200, false},
		{"POST", "/api/account/recovery-codes", `{"generated":true,"remaining":1,"total":1,"createdAt":1}`, 200, false},
	} {
		t.Run(tc.method+" "+tc.path, func(t *testing.T) {
			req := httptest.NewRequest(tc.method, tc.path, nil)
			res := &http.Response{StatusCode: tc.status, Header: http.Header{"Content-Type": {"application/json"}}}
			before := len(check.failures)
			inspect("response", req, res, []byte(tc.body))
			if (len(check.failures) == before) != tc.valid {
				t.Errorf("wanted valid=%t, failures %v", tc.valid, check.failures[before:])
			}
		})
	}
}
