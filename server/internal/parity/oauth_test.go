package parity

import (
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestLocalOAuthGrant(t *testing.T) {
	code := "ap_mcp_oauth_code_" + strings.Repeat("A", 43)
	for _, suffix := range []string{"", "&amp;state=duplicate", "&amp;error=invalid_request"} {
		srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if r.FormValue("state") != "a+b & c" || r.FormValue("client_id") != "client value" {
				t.Error("incorrect form encoding")
			}
			w.Header().Set("Content-Type", "text/html")
			if _, err := fmt.Fprintf(w, `<a href="https://consumer.example.test/callback?code=%s&amp;state=a%%2Bb+%%26+c&amp;iss=https%%3A%%2F%%2Fexample.test%s">`, code, suffix); err != nil {
				t.Error(err)
			}
		}))
		t.Cleanup(srv.Close)
		side := &Side{Base: srv.URL, HTTP: srv.Client(), Inputs: map[string]string{"client": "client value"}}
		c := Case{Name: "grant", Method: "POST", Path: "/api/oauth/authorize", Form: map[string]string{
			"client_id": "{{client}}", "state": "a+b & c", "redirect_uri": "https://consumer.example.test/callback",
		}, Issued: "oauth-code", Save: map[string]string{"code": "/code"}}
		_, err := side.send(c)
		if suffix == "" && (err != nil || side.vars["code"] != code) {
			t.Fatalf("grant: %v", err)
		}
		if suffix != "" && err == nil {
			t.Fatal("ambiguous grant accepted")
		}
		c.Body = []byte("{}")
		if _, err := side.send(c); err == nil {
			t.Fatal("mixed form and JSON accepted")
		}
	}
}
