package passkey_test

import (
	"testing"

	"github.com/es94111/AssetPilot/server/internal/golden"
	"github.com/es94111/AssetPilot/server/internal/passkey"
)

const origin = "https://asset.example.com"

func text(err error) string {
	if err == nil {
		return ""
	}
	return err.Error()
}

func TestRegistrationErrorsMatchNode(t *testing.T) {
	seen := map[string]bool{}
	for i, c := range golden.Load[struct {
		Challenge    string `json:"challenge"`
		Registration any    `json:"$registration"`
		OK           bool   `json:"ok"`
		Error        string `json:"error"`
	}](t, "passkey-register-errors") {
		reg, err := passkey.ParseRegistration(c.Registration)
		if err == nil {
			_, err = passkey.VerifyRegistration(reg, c.Challenge, origin)
		}
		if (err == nil) != c.OK || text(err) != c.Error {
			t.Fatalf("第 %d 組得到 %q，應為 %q", i, text(err), c.Error)
		}
		seen[c.Error[:min(len(c.Error), 24)]] = true
	}
	if len(seen) < 12 {
		t.Errorf("只涵蓋 %d 種結果：%v", len(seen), seen)
	}
}

func TestLoginErrorsMatchNode(t *testing.T) {
	seen := map[string]bool{}
	for i, c := range golden.Load[struct {
		Challenge string `json:"challenge"`
		Algorithm string `json:"algorithm"`
		Stored    uint32 `json:"stored"`
		OK        bool   `json:"ok"`
		Counter   uint32 `json:"counter"`
		PublicKey string `json:"$publicKey"`
		Assertion any    `json:"$assertion"`
		Error     string `json:"$error"`
	}](t, "passkey-login-errors") {
		var count uint32
		a, err := passkey.ParseAssertion(c.Assertion)
		if err == nil || a.ID != "cred-1" { // Node 先比對識別碼，才讀取 response
			count, err = passkey.Verify(a, passkey.Credential{ID: "cred-1", PublicKey: c.PublicKey, Algorithm: c.Algorithm, Counter: c.Stored}, c.Challenge, origin)
		}
		if (err == nil) != c.OK || text(err) != c.Error || (c.OK && count != c.Counter) {
			t.Fatalf("第 %d 組得到 %d %q，應為 %d %q", i, count, text(err), c.Counter, c.Error)
		}
		seen[c.Error[:min(len(c.Error), 24)]] = true
	}
	if len(seen) < 11 {
		t.Errorf("只涵蓋 %d 種結果：%v", len(seen), seen)
	}
}
