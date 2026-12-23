package parity

import (
	"encoding/json/v2"
	"strings"
	"testing"
)

func TestLocalPasskeyCeremonies(t *testing.T) {
	s := &Side{vars: map[string]string{}}
	prepare := func() {
		s.vars["ownerChallenge"] = strings.Repeat("A", 24)
		s.vars["ownerChallengeKey"] = "ba18412e-7394-4af7-8939-3b932e3bda05"
	}
	c := Case{Method: "POST", Path: "/api/account/passkey/register", Passkey: "owner", Headers: map[string]string{
		"Origin": "https://example.test", "Cookie": "authToken={{ownerToken}}",
	}}
	if _, err := s.passkeyRequest(c); err == nil {
		t.Fatal("missing challenge accepted")
	}
	prepare()
	wrong := c
	wrong.Passkey = "viewer"
	if _, err := s.passkeyRequest(wrong); err == nil {
		t.Fatal("different member accepted")
	}
	registration, err := s.passkeyRequest(c)
	if err != nil {
		t.Fatal(err)
	}
	var response struct {
		Registration struct {
			ID string `json:"id"`
		} `json:"registration"`
	}
	if json.Unmarshal(registration, &response) != nil || !opaqueSize(response.Registration.ID, 32) {
		t.Fatal("invalid test credential")
	}
	if _, err := s.passkeyRequest(c); err == nil {
		t.Fatal("registration challenge reused")
	}
	c.Path = "/api/auth/passkey/login"
	prepare()
	if _, err := s.passkeyRequest(c); err == nil {
		t.Fatal("missing server credential accepted")
	}
	s.vars["ownerCredential"] = response.Registration.ID
	prepare()
	if _, err := s.passkeyRequest(c); err != nil {
		t.Fatal(err)
	}
	if _, err := s.passkeyRequest(c); err == nil {
		t.Fatal("authentication challenge reused")
	}
}
