package keyring

import (
	"crypto/hkdf"
	"crypto/sha256"
	"encoding/base64"
	"errors"
	"fmt"
	"regexp"
	"strings"
	"unicode"
)

var base64Text = regexp.MustCompile(`^(?:[A-Za-z0-9+/]{4})*(?:[A-Za-z0-9+/]{2}==|[A-Za-z0-9+/]{3}=)?$`)

// ParseRootKEK 對應 keyringCore.ts 的 parseRootKek，沒有設定時回傳 nil。
func ParseRootKEK(value string) ([]byte, error) {
	raw := trim(value)
	if raw == "" {
		return nil, nil
	}
	if !base64Text.MatchString(raw) {
		return nil, errors.New("KEYRING_ROOT_KEK must be base64-encoded")
	}
	key, ok := decodeExact(base64.StdEncoding, raw)
	if !ok || len(key) != keyBytes {
		return nil, fmt.Errorf("KEYRING_ROOT_KEK must decode to exactly %d bytes", keyBytes)
	}
	return key, nil
}

// decodeExact 對應 Node「解碼後再編碼必須相同」的檢查。Go 會略過換行，也接受多餘的尾端位元。
func decodeExact(encoding *base64.Encoding, s string) ([]byte, bool) {
	b, err := encoding.DecodeString(s)
	return b, err == nil && encoding.EncodeToString(b) == s
}

// trim 對應 JavaScript 的 trim()。金鑰差一個字元就解不開，不能用規則不同的 strings.TrimSpace。
func trim(s string) string {
	return strings.TrimFunc(s, func(r rune) bool {
		return r == '\ufeff' || r != '\u0085' && unicode.IsSpace(r)
	})
}

func secretParams(key []byte, p Purpose, kid string) (derived, aad []byte, err error) {
	if !keyID.MatchString(kid) {
		return nil, nil, errors.New("Invalid key id") //nolint:staticcheck // 文字和 Node 相同
	}
	info := string(p) + ":" + kid
	derived, err = hkdf.Key(sha256.New, key, []byte("assetpilot:keyring:v1"), "assetpilot:"+info, keyBytes)
	return derived, []byte("assetpilot:secret:v1:" + info), err
}

// EncryptVersionedSecret 對應 encryptVersionedSecret，格式為 v1.<kid>.<iv>.<tag>.<密文>。
func EncryptVersionedSecret(plain string, key []byte, p Purpose, kid string) (string, error) {
	if len(key) == 0 || len(key) > maxPurposeBytes {
		return "", errInvalid
	}
	derived, aad, err := secretParams(key, p, kid)
	if err != nil {
		return "", err
	}
	defer clear(derived)
	iv, tag, data, err := seal(derived, []byte(plain), aad)
	if err != nil {
		return "", err
	}
	encode := base64.RawURLEncoding.EncodeToString
	return strings.Join([]string{"v1", kid, encode(iv), encode(tag), encode(data)}, "."), nil
}

// VersionedSecretKID 對應 parseVersionedSecret。舊格式的內容回傳 false。
func VersionedSecretKID(payload string) (kid string, ok bool) {
	parts := strings.Split(payload, ".")
	if len(parts) != 5 || parts[0] != "v1" || !keyID.MatchString(parts[1]) {
		return "", false
	}
	return parts[1], true
}

// DecryptVersionedSecret 對應 decryptVersionedSecret。
func DecryptVersionedSecret(payload string, key []byte, p Purpose, kid string) (string, error) {
	if got, ok := VersionedSecretKID(payload); !ok || got != kid {
		return "", errInvalid
	}
	var fields [3][]byte
	for i, part := range strings.Split(payload, ".")[2:] {
		b, ok := decodeExact(base64.RawURLEncoding, part)
		if !ok {
			return "", errInvalid
		}
		fields[i] = b
	}
	derived, aad, err := secretParams(key, p, kid)
	if err != nil {
		return "", err
	}
	defer clear(derived)
	plain, err := open(derived, fields[0], fields[1], fields[2], aad)
	return string(plain), err
}

// EncryptSecret 對應 lib/apiTokenCore.ts 的 encryptSecret，沒有版本的舊格式：
// <iv>.<tag>.<密文>，金鑰是 master 的 SHA-256。發票連線與收據辨識的設定仍使用這個格式。
func EncryptSecret(plain, master string) (string, error) {
	if master == "" {
		return "", errNoMaster
	}
	key := sha256.Sum256([]byte(master))
	defer clear(key[:])
	iv, tag, data, err := seal(key[:], []byte(plain), nil)
	if err != nil {
		return "", err
	}
	encode := base64.StdEncoding.EncodeToString
	return encode(iv) + "." + encode(tag) + "." + encode(data), nil
}

var errNoMaster = errors.New("缺少加密用的主密鑰")

// DecryptSecret 對應 decryptSecret，解開 EncryptSecret 的格式。
func DecryptSecret(payload, master string) (string, error) {
	if master == "" {
		return "", errNoMaster
	}
	parts := strings.Split(payload, ".")
	if len(parts) != 3 {
		return "", errInvalid
	}
	var fields [3][]byte
	for i, part := range parts {
		b, err := base64.StdEncoding.DecodeString(part)
		if err != nil {
			return "", errInvalid
		}
		fields[i] = b
	}
	key := sha256.Sum256([]byte(master))
	defer clear(key[:])
	plain, err := open(key[:], fields[0], fields[1], fields[2], nil)
	return string(plain), err
}
