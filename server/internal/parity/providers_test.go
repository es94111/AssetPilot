package parity

import (
	"strings"
	"testing"
)

func TestProviderBinding(t *testing.T) {
	side := &Side{vars: map[string]string{"providerState": strings.Repeat("A", 32), "providerBinding": strings.Repeat("c", 48)}}
	c := Case{Provider: "viewer", Method: "POST", Path: "/api/auth/google", Headers: map[string]string{
		"Origin": "https://example.test", "Cookie": "authToken={{ownerToken}}",
	}}
	if _, err := side.providerRequest(c); err == nil {
		t.Error("cross-member receipt accepted")
	}
	c.Headers["Cookie"] = "authToken={{viewerToken}}"
	if _, err := side.providerRequest(c); err != nil {
		t.Fatal(err)
	}
	if _, err := side.providerRequest(c); err == nil {
		t.Error("reused authorization state accepted")
	}
	c.Path = "/api/account/link-google"
	c.Headers["Origin"] = "https://other.example.test"
	if _, err := side.providerRequest(c); err == nil {
		t.Error("unexpected test origin accepted")
	}
}
