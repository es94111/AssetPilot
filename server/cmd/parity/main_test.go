package main

import (
	"fmt"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
)

func TestRejectUnsafeTargetAndIncompleteSuite(t *testing.T) {
	const valid = `{"name":"status","method":"GET","path":"/api/health","expectStatus":200}`
	for _, data := range []string{
		`{"left":9999,"right":9999,"cases":[` + valid + `]}`,
		`{"left":9999,"right":80,"cases":[` + valid + `]}`,
		`{"left":9999,"right":8888,"cases":[]}`,
		`{"left":9999,"right":8888,"cases":[{"name":"bad","method":"GET","path":"/api/health"}]}`,
		`{"left":9999,"right":8888,"cases":[` + strings.Replace(valid, "/api/health", "//host", 1) + `]}`,
		`{"left":9999,"right":8888,"cases":[` + strings.Replace(valid, "expectStatus", "status", 1) + `]}`,
	} {
		if err := run(strings.NewReader(data), []byte(testSpec)); err == nil || strings.Contains(err.Error(), "dial tcp") {
			t.Errorf("should stop before sending: %v", err)
		}
	}
}

func TestCompareRedirectWithoutFollowingOrPrintingCredentials(t *testing.T) {
	server := func(location string) int {
		s := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if r.URL.Path != "/api/test" {
				t.Error("followed redirect")
			}
			w.Header().Set("Location", location)
			w.WriteHeader(302)
		}))
		t.Cleanup(s.Close)
		return s.Listener.Addr().(*net.TCPAddr).Port
	}
	left := server("/one?code=private")
	compare := func(right int) error {
		return run(strings.NewReader(fmt.Sprintf(`{"left":%d,"right":%d,"cases":[{"name":"test","method":"GET","path":"/api/test","expectStatus":302}]}`, left, right)), []byte(testSpec))
	}
	if err := compare(server("/one?code=private")); err != nil {
		t.Fatal(err)
	}
	if err := compare(server("/two?code=private")); err == nil || !strings.Contains(err.Error(), "Location") || strings.Contains(err.Error(), "private") {
		t.Fatalf("unsafe difference: %v", err)
	}
}

func TestRepositoryContract(t *testing.T) {
	spec, err := os.ReadFile("../../../asset_openapi.yaml")
	if err != nil {
		t.Fatal(err)
	}
	check, err := newContract(spec)
	if err != nil {
		t.Fatal(err)
	}
	defer check.validator.Release()
	if ok, issues := check.validator.ValidateDocument(); !ok || len(issues) > 0 {
		t.Fatalf("OpenAPI 3.2 document failed validation (%d issues)", len(issues))
	}
	req := httptest.NewRequest("GET", "/api/transactions/test", nil)
	res := &http.Response{StatusCode: 200, Header: http.Header{"Content-Type": {"application/json"}}}
	inspect := check.inspect("A")
	const unclassified = `{"id":"t","accountId":null,"toAccountId":null,"type":"expense","amount":1,"currency":"TWD","originalAmount":1,"fxRate":"1","fxFee":null,"twdAmount":1,
		"date":"2026-12-26","categoryId":null,"note":"","excludeFromStats":false,"isFxFee":false,"linkedId":"","sourceRecurringId":null,"sourceRecurringName":null,"scheduledDate":null,
		"createdAt":1,"updatedAt":1,"tags":[],"attachments":[]}`
	inspect("unclassified", req, res, []byte(unclassified))
	if err := check.result(1); err != nil {
		t.Fatal(err)
	}
	inspect("wrong-type", req, res, []byte(strings.Replace(unclassified, `"categoryId":null`, `"categoryId":false`, 1)))
	if err := check.result(2); err == nil {
		t.Fatal("categoryId must be a string or null")
	}
}

const testSpec = `openapi: 3.2.0
info: {title: Example, version: "1"}
paths:
  /api/test:
    get:
      responses:
        '302':
          description: Continue
  /api/items/{id}:
    get:
      parameters:
        - {name: id, in: path, required: true, schema: {type: string}}
      responses:
        '200':
          description: Result
          content:
            application/json:
              schema:
                type: object
                required: [count]
                properties:
                  count: {type: integer}
`

func TestIdenticalResponsesMustBothMatchContract(t *testing.T) {
	for _, tc := range []struct {
		name, path, media, body string
		status                  int
		valid                   bool
	}{
		{"valid", "items/private", "application/json; charset=utf-8", `{"count":1}`, 200, true},
		{"missing", "items/private", "application/json", `{"secret":"private"}`, 200, false},
		{"type", "items/private", "application/json", `{"count":"private"}`, 200, false},
		{"malformed", "items/private", "application/json", `{private`, 200, false},
		{"empty", "items/private", "application/json", "", 200, false},
		{"null", "items/private", "application/json", "null", 200, false},
		{"trailing", "items/private", "application/json", `{"count":1}{}`, 200, false},
		{"duplicate", "items/private", "application/json", `{"count":1,"count":2}`, 200, false},
		{"status", "items/private", "application/json", `{"count":1}`, 201, false},
		{"media", "items/private", "text/plain", `{"count":1}`, 200, false},
		{"path", "private", "application/json", `{"count":1}`, 200, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			server := func() int {
				s := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
					w.Header().Set("Content-Type", tc.media)
					w.WriteHeader(tc.status)
					_, _ = w.Write([]byte(tc.body))
				}))
				t.Cleanup(s.Close)
				return s.Listener.Addr().(*net.TCPAddr).Port
			}
			input := fmt.Sprintf(`{"left":%d,"right":%d,"cases":[{"name":"items/success","method":"GET","path":"/api/%s?code=private","expectStatus":%d}]}`, server(), server(), tc.path, tc.status)
			err := run(strings.NewReader(input), []byte(testSpec))
			if tc.valid {
				if err != nil {
					t.Fatal(err)
				}
				return
			}
			if err == nil || !strings.Contains(err.Error(), "OpenAPI 2/2") || strings.Contains(err.Error(), "private") {
				t.Fatalf("expected two redacted contract failures, got %v", err)
			}
		})
	}
}
