// Package passkey 核對 WebAuthn 註冊資料與登入簽章。
//
// 錯誤文字和檢查順序與 Node 使用的 @passwordless-id/webauthn 相同，因為 API 會把它
// 接在「Passkey 驗證失敗：」後面顯示。中文的錯誤是 Go 多做的檢查，Node 沒有。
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
	"fmt"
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

// clientData 的欄位可能不存在，錯誤訊息要顯示成 undefined。
type clientData struct {
	Type        *string `json:"type"`
	Challenge   *string `json:"challenge"`
	Origin      *string `json:"origin"`
	CrossOrigin bool    `json:"crossOrigin"`
	TopOrigin   *string `json:"topOrigin"`
}

const (
	flagUserPresent  = 1 << 0
	flagUserVerified = 1 << 2
)

// nodeError 是 Node 版的英文訊息，開頭大寫、有句點都要照原樣。
func nodeError(format string, args ...any) error { return fmt.Errorf(format, args...) }

// decode 失敗時使用 atob 的錯誤文字。
func decode(s string) ([]byte, error) {
	s = strings.TrimRight(s, "=")
	b, err := base64.RawURLEncoding.DecodeString(s)
	switch {
	case err == nil:
		return b, nil
	case strings.Trim(s, "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_") == "":
		return nil, nodeError("The string to be decoded is not correctly encoded.")
	}
	return nil, nodeError("Invalid character")
}

// Verify 通過時回傳新的計數器。challenge 必須已從記憶體取出並作廢；
// origin 只能來自伺服器設定，不能取自請求。
func Verify(a Assertion, c Credential, challenge, origin string) (uint32, error) {
	if challenge == "" || origin == "" {
		return 0, errNoExpectation
	}
	if a.ID != c.ID {
		return 0, nodeError("Credential ID mismatch: %s vs %s", a.ID, c.ID)
	}
	auth, cdj, err := verifySignature(a, c)
	if err != nil {
		return 0, err
	}
	cd, err := parseClient(cdj)
	if err != nil {
		return 0, err
	}
	if len(auth) < 37 {
		return 0, errShortData
	}
	if err := verifyClient(cd, "webauthn.get", "clientData", challenge, origin); err != nil {
		return 0, err
	}
	if err := verifyRP(cd, auth); err != nil {
		return 0, err
	}
	count := binary.BigEndian.Uint32(auth[33:37])
	switch {
	case auth[32]&flagUserPresent == 0:
		return 0, nodeError("Unexpected authenticator flags: missing userPresent")
	case auth[32]&flagUserVerified == 0:
		return 0, nodeError("Unexpected authenticator flags: missing userVerified")
	}
	if err := CheckCounter(count, c.Counter); err != nil {
		return 0, err
	}
	return count, nil
}

// CheckCounter 拒絕沒有增加的計數器，那代表 Passkey 可能被複製。stored 是 0 時不檢查。
// Verify 已經檢查過一次，寫入前要在上鎖後用最新的值再檢查。
func CheckCounter(count, stored uint32) error {
	if stored > 0 && count <= stored {
		return nodeError("Unexpected authenticator counter: %d (should be > %d)", count, stored)
	}
	return nil
}

var (
	errNoExpectation = errors.New("缺少伺服器端挑戰碼或來源")
	errShortData     = nodeError("Offset is outside the bounds of the DataView")
)

func parseClient(cdj []byte) (clientData, error) {
	var cd clientData
	if len(cdj) == 0 {
		return cd, nodeError("Unexpected end of JSON input")
	}
	return cd, json.Unmarshal(cdj, &cd)
}

func show(v *string) string {
	if v == nil {
		return "undefined"
	}
	return *v
}

// verifyClient 核對瀏覽器簽入的操作類型、來源與挑戰碼。label 是兩種操作的錯誤文字中不同的部分。
func verifyClient(cd clientData, ceremony, label, challenge, origin string) error {
	switch {
	case show(cd.Type) != ceremony:
		return nodeError("Unexpected %s type: %s", label, show(cd.Type))
	case show(cd.Origin) != origin:
		return nodeError("Unexpected ClientData origin: %s", show(cd.Origin))
	case cd.CrossOrigin:
		return nodeError("Unexpected ClientData crossOrigin/topOrigin: crossOrigin=true, topOrigin=%s", show(cd.TopOrigin))
	case subtle.ConstantTimeCompare([]byte(show(cd.Challenge)), []byte(challenge)) != 1:
		return nodeError("Unexpected ClientData challenge: %s", show(cd.Challenge))
	}
	return nil
}

// verifyRP 用 clientData 的來源計算預期的網站識別碼，和 Node 相同。
// 單獨使用不安全，一定要搭配 verifyClient 確認來源就是伺服器設定的那一個。
func verifyRP(cd clientData, auth []byte) error {
	u, err := url.Parse(show(cd.Origin))
	if err != nil || u.Hostname() == "" || (u.Scheme != "https" && u.Scheme != "http") {
		return nodeError("Invalid URL")
	}
	want := sha256.Sum256([]byte(strings.ToLower(u.Hostname())))
	if subtle.ConstantTimeCompare(auth[:32], want[:]) != 1 {
		encode := base64.URLEncoding.EncodeToString
		return nodeError("Unexpected RpIdHash: %s vs %s", encode(auth[:32]), encode(want[:]))
	}
	return nil
}

// verifySignature 通過時回傳解碼後的 authenticatorData 與 clientDataJSON。
func verifySignature(a Assertion, c Credential) (auth, cdj []byte, err error) {
	if c.Algorithm != "ES256" && c.Algorithm != "RS256" {
		return nil, nil, nodeError("Unknown or unsupported crypto algorithm: %s. Only 'RS256' and 'ES256' are supported.", c.Algorithm)
	}
	spki, err := decode(c.PublicKey)
	if err != nil {
		return nil, nil, err
	}
	pub, err := x509.ParsePKIXPublicKey(spki)
	if err != nil {
		return nil, nil, nodeError("Invalid keyData")
	}
	if cdj, err = decode(a.Response.ClientDataJSON); err != nil {
		return nil, nil, err
	}
	if auth, err = decode(a.Response.AuthenticatorData); err != nil {
		return nil, nil, err
	}
	sig, err := decode(a.Response.Signature)
	if err != nil {
		return nil, nil, err
	}
	cdHash := sha256.Sum256(cdj)
	digest := sha256.Sum256(append(append([]byte{}, auth...), cdHash[:]...))
	if !validSignature(c.Algorithm, pub, digest[:], sig) {
		return nil, nil, nodeError("Invalid signature: %s", a.Response.Signature)
	}
	return auth, cdj, nil
}

func validSignature(alg string, pub any, digest, sig []byte) bool {
	switch k := pub.(type) {
	case *ecdsa.PublicKey:
		return alg == "ES256" && k.Curve == elliptic.P256() && ecdsa.VerifyASN1(k, digest, sig)
	case *rsa.PublicKey:
		return alg == "RS256" && rsa.VerifyPKCS1v15(k, crypto.SHA256, digest, sig) == nil
	}
	return false
}
