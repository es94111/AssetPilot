package parity

import (
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/sha256"
	"crypto/x509"
	"encoding/base64"
	"encoding/json/v2"
	"errors"
)

// Each local side and member owns an independent, short-lived software
// authenticator. No user key store, imported key, or external origin is used.
type testDevice struct {
	key *ecdsa.PrivateKey
	id  string
}

func (s *Side) passkeyRequest(c Case) ([]byte, error) {
	role := c.Passkey
	bad := errors.New("本機 Passkey 測試缺少有效的成員、來源或挑戰")
	setup := c.Path == "/api/setup/passkey/register"
	recovery := c.Path == "/api/auth/recovery/complete"
	cookie := "authToken={{" + role + "Token}}"
	if setup && role == "owner" {
		cookie = ""
	}
	if recovery {
		cookie += "; recoveryToken={{" + role + "Recovery}}"
	}
	if c.Method != "POST" || (role != "owner" && role != "viewer") || c.Headers["Origin"] != "https://example.test" ||
		c.Headers["Cookie"] != cookie || len(c.Body) > 0 || c.Raw != nil || c.Form != nil || c.Replay != "" {
		return nil, bad
	}
	key, challenge := s.vars[role+"ChallengeKey"], s.vars[role+"Challenge"]
	if !challengeKey.MatchString(key) || !opaqueSize(challenge, 18) {
		return nil, bad
	}
	delete(s.vars, role+"ChallengeKey")
	delete(s.vars, role+"Challenge")
	register := setup || recovery || c.Path == "/api/account/passkey/register"
	if !register && c.Path != "/api/auth/passkey/login" {
		return nil, bad
	}
	if s.devices == nil {
		s.devices = make(map[string]testDevice)
	}
	dev := s.devices[role]
	ceremony := "webauthn.get"
	field := "authentication"
	encode := base64.RawURLEncoding.EncodeToString
	rp := sha256.Sum256([]byte("example.test"))
	data := append(rp[:], 5, 0, 0, 0, 1) // UP and UV, first signed assertion
	response := map[string]any{}
	if register {
		ceremony, field = "webauthn.create", "registration"
		private, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
		if err != nil {
			return nil, err
		}
		der, err := x509.MarshalPKIXPublicKey(&private.PublicKey)
		if err != nil {
			return nil, err
		}
		point, err := private.PublicKey.Bytes()
		if err != nil {
			return nil, err
		}
		id := make([]byte, 32)
		if _, err = rand.Read(id); err != nil {
			return nil, err
		}
		dev = testDevice{key: private, id: encode(id)}
		s.devices[role] = dev
		// Registration includes a zero AAGUID, a 32-byte credential ID and a
		// CBOR-encoded EC2 public key (ES256, P-256, x and y).
		data[32], data[36] = 0x45, 0
		data = append(data, make([]byte, 16)...)
		data = append(data, 0, 32)
		data = append(data, id...)
		data = append(data, 0xa5, 1, 2, 3, 0x26, 0x20, 1, 0x21, 0x58, 32)
		data = append(data, point[1:33]...)
		data = append(data, 0x22, 0x58, 32)
		data = append(data, point[33:]...)
		attestation := append([]byte("\xa3\x63fmt\x64none\x67attStmt\xa0\x68authData\x58"), byte(len(data)))
		response["attestationObject"] = encode(append(attestation, data...))
		response["publicKey"] = encode(der)
		s.Receipts = append(s.Receipts, Receipt{Kind: "passkey", Digest: fingerprint(dev.id), Extra: fingerprint(encode(der))})
		response["publicKeyAlgorithm"] = -7
		response["transports"] = []string{"internal"}
	} else if dev.key == nil || dev.id != s.vars[role+"Credential"] {
		return nil, bad
	}
	client, err := json.Marshal(map[string]any{"type": ceremony, "challenge": challenge, "origin": "https://example.test", "crossOrigin": false})
	if err != nil {
		return nil, err
	}
	response["clientDataJSON"] = encode(client)
	response["authenticatorData"] = encode(data)
	if !register {
		clientHash := sha256.Sum256(client)
		digest := sha256.Sum256(append(data, clientHash[:]...))
		signature, err := ecdsa.SignASN1(rand.Reader, dev.key, digest[:])
		if err != nil {
			return nil, err
		}
		response["signature"] = encode(signature)
		response["userHandle"] = encode([]byte(role))
	}
	body := map[string]any{"challengeKey": key, field: map[string]any{"id": dev.id, "type": "public-key", "response": response}}
	if setup {
		if s.Inputs["setupToken"] == "" {
			return nil, bad
		}
		body["token"] = s.Inputs["setupToken"]
		body["email"] = "first@example.test"
		body["displayName"] = "初始測試"
	}
	return json.Marshal(body)
}
