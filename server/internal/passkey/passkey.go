// Package passkey 核對 WebAuthn 註冊資料與登入簽章。
package passkey

import (
	"crypto"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rsa"
	"crypto/sha256"
	"crypto/subtle"
	"crypto/x509"
	"encoding/base64"
	"encoding/binary"
	"encoding/json/v2"
	"errors"
	"net/url"
	"strings"
)

type Assertion struct {
	ID       string `json:"id"`
	Response struct {
		AuthenticatorData string `json:"authenticatorData"`
		ClientDataJSON    string `json:"clientDataJSON"`
		Signature         string `json:"signature"`
	} `json:"response"`
}

type Credential struct {
	ID         string // passkey_credentials.credential_id
	PublicKey  string // base64url 編碼的 SPKI，不是 COSE
	Algorithm  string // 登入支援 ES256、RS256。註冊另有 EdDSA 合成案例。
	Transports []string
	Counter    uint32
}

type clientData struct {
	Type        string `json:"type"`
	Challenge   string `json:"challenge"`
	Origin      string `json:"origin"`
	CrossOrigin bool   `json:"crossOrigin"`
}

const (
	flagUserPresent  = 1 << 0
	flagUserVerified = 1 << 2
)

func decode(s string) ([]byte, error) {
	return base64.RawURLEncoding.DecodeString(strings.TrimRight(s, "="))
}

// Verify 通過時回傳新的計數器。challenge 必須已從記憶體取出並作廢；
// origin 只能來自伺服器設定，不能取自請求。
func Verify(a Assertion, c Credential, challenge, origin string) (uint32, error) {
	if a.ID != c.ID {
		return 0, errors.New("credential 不符")
	}
	spki, e1 := decode(c.PublicKey)
	auth, e2 := decode(a.Response.AuthenticatorData)
	cdj, e3 := decode(a.Response.ClientDataJSON)
	sig, e4 := decode(a.Response.Signature)
	if err := errors.Join(e1, e2, e3, e4); err != nil {
		return 0, err
	}
	if len(auth) < 37 {
		return 0, errors.New("authenticatorData 太短")
	}
	pub, err := x509.ParsePKIXPublicKey(spki)
	if err != nil {
		return 0, err
	}
	cdHash := sha256.Sum256(cdj)
	digest := sha256.Sum256(append(append([]byte{}, auth...), cdHash[:]...))
	if !verifySignature(c.Algorithm, pub, digest[:], sig) {
		return 0, errors.New("簽章不符")
	}

	if err := verifyClient(cdj, auth, "webauthn.get", challenge, origin); err != nil {
		return 0, err
	}
	count := binary.BigEndian.Uint32(auth[33:37])
	if c.Counter > 0 && count <= c.Counter {
		return 0, errors.New("計數器沒有增加")
	}
	return count, nil
}

// 呼叫端已檢查 authenticatorData 至少有 37 個位元組。
func verifyClient(cdj, auth []byte, ceremony, challenge, origin string) error {
	if challenge == "" || origin == "" {
		return errors.New("缺少伺服器端挑戰碼或來源")
	}
	var cd clientData
	if err := json.Unmarshal(cdj, &cd); err != nil {
		return err
	}
	switch {
	case cd.Type != ceremony:
		return errors.New("type 不符")
	case cd.Origin != origin:
		return errors.New("origin 不符")
	case cd.CrossOrigin:
		return errors.New("不接受跨網站請求")
	case subtle.ConstantTimeCompare([]byte(cd.Challenge), []byte(challenge)) != 1:
		return errors.New("challenge 不符")
	}
	u, err := url.Parse(origin)
	if err != nil || u.Hostname() == "" || (u.Scheme != "https" && u.Scheme != "http") {
		return errors.New("伺服器來源無效")
	}
	rp := sha256.Sum256([]byte(strings.ToLower(u.Hostname())))
	if subtle.ConstantTimeCompare(auth[:32], rp[:]) != 1 {
		return errors.New("rpId 不符")
	}
	if auth[32]&flagUserPresent == 0 || auth[32]&flagUserVerified == 0 {
		return errors.New("缺少使用者驗證")
	}
	return nil
}

func verifySignature(alg string, pub any, digest, sig []byte) bool {
	switch k := pub.(type) {
	case *ecdsa.PublicKey:
		return alg == "ES256" && k.Curve == elliptic.P256() && ecdsa.VerifyASN1(k, digest, sig)
	case *rsa.PublicKey:
		return alg == "RS256" && rsa.VerifyPKCS1v15(k, crypto.SHA256, digest, sig) == nil
	}
	return false
}
