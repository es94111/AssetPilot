package parity

import (
	"fmt"
	"net/http"
	"strings"
	"testing"
)

func TestIdentityReceipts(t *testing.T) {
	token := strings.Repeat("a", 48)
	state := strings.Repeat("B", 32)
	response := &http.Response{Header: http.Header{"Set-Cookie": {"apple_oauth_txn=" + token + "; Path=/; HttpOnly"}}}
	for _, tc := range []struct {
		kind, body string
		valid      bool
	}{
		{"apple", fmt.Sprintf(`{"state":"%s","nonce":"%s","bindingToken":"%s"}`, state, strings.Repeat("C", 32), token), true},
		{"apple", fmt.Sprintf(`{"state":"%s","nonce":"%s","bindingToken":"%s"}`, state, state, token), false},
		{"google", fmt.Sprintf(`{"state":"%s","bindingToken":"%s"}`, state, token), false},
		{"challenge", `{"key":"wrong","challenge":"BBBBBBBBBBBBBBBBBBBBBBBB"}`, false},
		{"ticket", `{"ticket":"too-short"}`, false},
		{"nonce", `{"nonce":"BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB","extra":true}`, true},
	} {
		filtered, issued, ok := identityResponse(response, []byte(tc.body), tc.kind)
		if ok != tc.valid || (ok && (issued != state || strings.Contains(string(filtered), state))) {
			t.Errorf("%s: unexpected receipt", tc.kind)
		}
		if ok && tc.kind == "nonce" && !strings.Contains(string(filtered), `"extra":true`) {
			t.Error("other fields removed")
		}
	}
}
