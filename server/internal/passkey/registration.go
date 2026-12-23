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
	res := reg.Response
	auth, e1 := decode(res.AuthenticatorData)
	cdj, e2 := decode(res.ClientDataJSON)
	id, e3 := decode(reg.ID)
	if err := errors.Join(e1, e2, e3); err != nil {
		return Credential{}, err
	}

	// 37 位元組的共用欄位、16 位元組 AAGUID、2 位元組的識別碼長度。
	const flagAttestedData = 1 << 6
	if len(auth) < 55 || auth[32]&flagAttestedData == 0 {
		return Credential{}, errors.New("缺少註冊憑證資料")
	}
	if err := verifyClient(cdj, auth, "webauthn.create", challenge, origin); err != nil {
		return Credential{}, err
	}
	size := int(binary.BigEndian.Uint16(auth[53:55]))
	if size == 0 || size > len(auth)-55 || !bytes.Equal(id, auth[55:55+size]) {
		return Credential{}, errors.New("註冊憑證識別碼不符")
	}
	alg, err := registrationAlgorithm(res.PublicKey, res.PublicKeyAlgorithm)
	if err != nil {
		return Credential{}, err
	}
	// 對應 passkeyInsertParams，註冊後的資料庫計數器由零開始。
	return Credential{
		ID: reg.ID, PublicKey: res.PublicKey, Algorithm: alg, Transports: slices.Clone(res.Transports),
	}, nil
}

func registrationAlgorithm(encoded string, algorithm int) (string, error) {
	der, err := decode(encoded)
	if err != nil {
		return "", err
	}
	publicKey, err := x509.ParsePKIXPublicKey(der)
	if err != nil {
		return "", err
	}
	switch key := publicKey.(type) {
	case *ecdsa.PublicKey:
		if algorithm == -7 && key.Curve == elliptic.P256() {
			return "ES256", nil
		}
	case *rsa.PublicKey:
		if algorithm == -257 {
			return "RS256", nil
		}
	case ed25519.PublicKey:
		if algorithm == -8 {
			return "EdDSA", nil
		}
	}
	return "", errors.New("不支援的註冊演算法或公鑰類型不符")
}
