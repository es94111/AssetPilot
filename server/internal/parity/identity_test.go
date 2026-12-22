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

func TestRecoveryReceipts(t *testing.T) {
	res := &http.Response{Header: http.Header{}}
	body := []byte(`{"success":true,"expiresInSeconds":600}`)
	for _, tc := range []struct {
		attrs string
		ok    bool
	}{
		{"Path=/api/auth/recovery; Max-Age=600; HttpOnly; SameSite=Strict", true},
		{"Path=/; Max-Age=600; HttpOnly; SameSite=Strict", false},
		{"Path=/api/auth/recovery; Max-Age=600; SameSite=Strict", false},
		{"Path=/api/auth/recovery; Max-Age=600; HttpOnly; SameSite=Lax", false},
	} {
		res.Header.Set("Set-Cookie", "recoveryToken="+strings.Repeat("A", 43)+"; "+tc.attrs)
		if _, _, ok := identityResponse(res, body, "recovery-session"); ok != tc.ok {
			t.Error("unexpected recovery cookie validation")
		}
	}
	codes := make([]string, 10)
	for i := range codes {
		codes[i] = fmt.Sprintf(`"000%d-AAAA-BBBB-CCCC-DDDD-EEEE-FFFF-GGGG"`, i)
	}
	receipt := func() ([]byte, string, bool) {
		raw := []byte(`{"remaining":10,"codes":[` + strings.Join(codes, ",") + `]}`)
		return identityResponse(res, raw, "recovery-codes")
	}
	filtered, first, ok := receipt()
	if !ok || first == "" || strings.Contains(string(filtered), "AAAA") || !strings.Contains(string(filtered), `"remaining":10`) {
		t.Fatal("invalid recovery response")
	}
	codes[1] = codes[0]
	if _, _, ok := receipt(); ok {
		t.Fatal("duplicate recovery code accepted")
	}
	codes = codes[1:]
	if _, _, ok := receipt(); ok {
		t.Fatal("missing recovery code accepted")
	}
}
