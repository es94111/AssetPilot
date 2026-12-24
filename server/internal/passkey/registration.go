package passkey

import (
	"bytes"
	"crypto/ecdsa"
	"crypto/ed25519"
	"crypto/elliptic"
	"crypto/rsa"
	"crypto/x509"
	"encoding/binary"
	"errors"
	"slices"
)

type Registration struct {
	ID       string `json:"id"`
	Response struct {
		AuthenticatorData  string   `json:"authenticatorData"`
		ClientDataJSON     string   `json:"clientDataJSON"`
		PublicKey          string   `json:"publicKey"`
		PublicKeyAlgorithm int      `json:"publicKeyAlgorithm"`
		Transports         []string `json:"transports"`
	} `json:"response"`
}

// VerifyRegistration 核對現有前端傳回的 SPKI、憑證識別碼及註冊請求。
// 挑戰碼須由呼叫端取出並作廢，origin 只可用伺服器信任清單的值。
// 此函式不處理 attestationObject 或裝置證書信任鏈。
func VerifyRegistration(reg Registration, challenge, origin string) (Credential, error) {
	if challenge == "" || origin == "" {
		return Credential{}, errNoExpectation
	}
	res := reg.Response
	cdj, err := decode(res.ClientDataJSON)
	if err != nil {
		return Credential{}, err
	}
	cd, err := parseClient(cdj)
	if err != nil {
		return Credential{}, err
	}
	auth, err := decode(res.AuthenticatorData)
	if err != nil {
		return Credential{}, err
	}
	if len(auth) < 37 {
		return Credential{}, errShortData
	}
	if auth[32]&flagUserVerified == 0 {
		return Credential{}, nodeError("User verification required but not satisfied.")
	}
	if err := verifyRP(cd, auth); err != nil {
		return Credential{}, err
	}
	if err := verifyClient(cd, "webauthn.create", "ClientData", challenge, origin); err != nil {
		return Credential{}, err
	}
	alg, ok := map[int]string{-7: "ES256", -8: "EdDSA", -257: "RS256"}[res.PublicKeyAlgorithm]
	if !ok {
		return Credential{}, nodeError("Unknown algorithm code: %d", res.PublicKeyAlgorithm)
	}
	if err := verifyAttested(reg, auth); err != nil {
		return Credential{}, err
	}
	// 對應 passkeyInsertParams，註冊後的資料庫計數器由零開始。
	return Credential{
		ID: reg.ID, PublicKey: res.PublicKey, Algorithm: alg, Transports: slices.Clone(res.Transports),
	}, nil
}

// verifyAttested 核對 Node 沒有檢查的部分：憑證識別碼要和驗證器簽發的相同，公鑰要符合宣告的演算法。
func verifyAttested(reg Registration, auth []byte) error {
	// 37 位元組的共用欄位、16 位元組 AAGUID、2 位元組的識別碼長度。
	const flagAttestedData = 1 << 6
	if len(auth) < 55 || auth[32]&flagAttestedData == 0 || auth[32]&flagUserPresent == 0 {
		return errors.New("缺少註冊憑證資料")
	}
	id, err := decode(reg.ID)
	if err != nil {
		return err
	}
	size := int(binary.BigEndian.Uint16(auth[53:55]))
	if size == 0 || size > len(auth)-55 || !bytes.Equal(id, auth[55:55+size]) {
		return errors.New("註冊憑證識別碼不符")
	}
	der, err := decode(reg.Response.PublicKey)
	if err != nil {
		return err
	}
	publicKey, err := x509.ParsePKIXPublicKey(der)
	if err != nil {
		return errors.New("公鑰格式錯誤")
	}
	algorithm, match := reg.Response.PublicKeyAlgorithm, false
	switch key := publicKey.(type) {
	case *ecdsa.PublicKey:
		match = algorithm == -7 && key.Curve == elliptic.P256()
	case *rsa.PublicKey:
		match = algorithm == -257
	case ed25519.PublicKey:
		match = algorithm == -8
	}
	if !match {
		return errors.New("註冊演算法與公鑰類型不符")
	}
	return nil
}
