package parity

import (
	"crypto"
	"crypto/rand"
	"crypto/rsa"
	"crypto/sha256"
	"crypto/x509"
	"encoding/base64"
	"encoding/json/v2"
	"errors"
	"time"
)

// Produce only the four fixture requests used by the loopback driver. Never
// accept a caller-specified audience, issuer, claims or destination.
func (s *Side) providerRequest(c Case) ([]byte, error) {
	role := c.Provider
	invalid := errors.New("本機身分服務測試缺少成員或授權資料")
	if (role != "owner" && role != "viewer") || c.Method != "POST" || c.Headers["Origin"] != "https://example.test" ||
		c.Headers["Cookie"] != "authToken={{"+role+"Token}}" || len(c.Body) > 0 || c.Raw != nil || c.Form != nil || c.Replay != "" || c.Passkey != "" {
		return nil, invalid
	}
	if c.Path == "/api/account/link-google" {
		return json.Marshal(map[string]string{"credential": "local-" + role})
	}
	state, binding := s.vars["providerState"], s.vars["providerBinding"]
	if !opaqueSize(state, 24) || !bindingPattern.MatchString(binding) {
		return nil, invalid
	}
	delete(s.vars, "providerState")
	delete(s.vars, "providerBinding")
	body := map[string]string{"state": state, "bindingToken": binding}
	switch c.Path {
	case "/api/auth/google":
		body["turnstileToken"] = "local-google-" + role
		body["code"] = "local-" + role
		body["redirect_uri"] = "https://example.test/app/google-callback"
	case "/api/auth/apple", "/api/account/link-apple":
		if c.Path == "/api/auth/apple" {
			body["turnstileToken"] = "local-apple-" + role
		}
		nonce := s.vars["providerNonce"]
		delete(s.vars, "providerNonce")
		if !opaqueSize(nonce, 24) {
			return nil, invalid
		}
		key, err := base64.StdEncoding.DecodeString(s.Inputs["fixtureSigner"])
		if err != nil {
			return nil, invalid
		}
		decoded, err := x509.ParsePKCS8PrivateKey(key)
		signer, ok := decoded.(*rsa.PrivateKey)
		if err != nil || !ok {
			return nil, invalid
		}
		now := time.Now().Unix()
		claims, err := json.Marshal(map[string]any{"iss": "https://appleid.apple.com", "aud": "example.test.parity", "sub": "apple-" + role,
			"iat": now, "exp": now + 300, "email": role + "@example.test", "email_verified": true, "nonce": nonce})
		if err != nil {
			return nil, err
		}
		encode := base64.RawURLEncoding.EncodeToString
		data := encode([]byte(`{"alg":"RS256","kid":"fixture","typ":"JWT"}`)) + "." + encode(claims)
		hash := sha256.Sum256([]byte(data))
		sig, err := rsa.SignPKCS1v15(rand.Reader, signer, crypto.SHA256, hash[:])
		if err != nil {
			return nil, invalid
		}
		body["identityToken"] = data + "." + encode(sig)
	default:
		return nil, invalid
	}
	return json.Marshal(body)
}
