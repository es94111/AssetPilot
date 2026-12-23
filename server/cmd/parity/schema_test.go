package main

import (
	"net/http"
	"net/http/httptest"
	"os"
	"testing"

	"github.com/pb33f/libopenapi"
	"github.com/pb33f/libopenapi/orderedmap"
)

// An operation that only describes a status code never checks the response fields.
func TestSuccessResponseSchemas(t *testing.T) {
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
				if status[0] != '2' {
					continue
				}
				// Token revocation returns 200 with an empty body, including for unknown tokens.
				if status == "204" || (op.OperationId == "createOauthRevoke" && status == "200") {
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
					}
				}
			}
		}
	}
}

// Exercise response variants that cannot be inferred from a single successful request.
func TestSuccessResponseVariants(t *testing.T) {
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
