package parity

import (
	"encoding/json/v2"
	"errors"
)

// Produce only the fixture requests used by the loopback driver. Never
// accept a caller-specified identity or destination.
func (s *Side) providerRequest(c Case) ([]byte, error) {
	role := c.Provider
	invalid := errors.New("本機身分服務測試缺少成員或授權資料")
	cookie := "authToken={{" + role + "Token}}"
	if role == "other" { // 另一個 Google 帳號：登入時還沒有 Cookie，綁定時是 owner 送出
		cookie = ""
		if c.Path == "/api/account/link-google" {
			cookie = "authToken={{ownerToken}}"
		}
	}
	if (role != "owner" && role != "viewer" && role != "other") || c.Method != "POST" || c.Headers["Origin"] != "https://example.test" ||
		c.Headers["Cookie"] != cookie || len(c.Body) > 0 || c.Raw != nil || c.Form != nil || c.Replay != "" || c.Passkey != "" {
		return nil, invalid
	}
	if c.Path == "/api/account/link-google" && s.vars["providerState"] == "" {
		return json.Marshal(map[string]string{"credential": "local-" + role})
	}
	state, binding := s.vars["providerState"], s.vars["providerBinding"]
	if !opaqueSize(state, 24) || !bindingPattern.MatchString(binding) {
		return nil, invalid
	}
	delete(s.vars, "providerState")
	delete(s.vars, "providerBinding")
	if c.Path == "/api/account/link-google" {
		return json.Marshal(map[string]string{"state": state, "code": "local-" + role, "redirect_uri": "https://example.test/app/google-callback"})
	}
	if c.Path != "/api/auth/google" {
		return nil, invalid
	}
	return json.Marshal(map[string]string{
		"state": state, "bindingToken": binding, "turnstileToken": "local-google-" + role, "code": "local-" + role,
		"redirect_uri": "https://example.test/app/google-callback",
	})
}
