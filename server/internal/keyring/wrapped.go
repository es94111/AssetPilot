// Package keyring 管理用途金鑰、root KEK 與照片加密格式，對應 lib/keyring.ts 等四個檔案。
package keyring

import (
	"bytes"
	"crypto/aes"
	"crypto/cipher"
	"encoding/base64"
	"errors"
	"regexp"
	"strings"
)

const (
	keyBytes        = 32
	ivBytes         = 12
	tagBytes        = 16
	maxPurposeBytes = 4096
	photoMagic      = "APX1"
)

type WrappedKey struct {
	IV         string `json:"iv"`
	Tag        string `json:"tag"`
	Ciphertext string `json:"ciphertext"`
}

type WrappedDEK struct {
	IV      string `json:"iv"`
	Tag     string `json:"tag"`
	Wrapped string `json:"wrapped"`
}

var (
	keyID      = regexp.MustCompile(`^k_[A-Za-z0-9_-]{8,64}$`)
	errInvalid = errors.New("金鑰或密文格式錯誤")
)

func newGCM(key []byte) (cipher.AEAD, error) {
	if len(key) != keyBytes {
		return nil, errInvalid
	}
	block, err := aes.NewCipher(key)
	if err != nil {
		return nil, err
	}
	return cipher.NewGCMWithRandomNonce(block)
}

// Go 的隨機 nonce 格式為 IV、密文、標籤。Node 的三個欄位分開存放。
func seal(key, plain, aad []byte) (iv, tag, data []byte, err error) {
	aead, err := newGCM(key)
	if err != nil {
		return nil, nil, nil, err
	}
	b := aead.Seal(nil, nil, plain, aad)
	end := len(b) - tagBytes
	return b[:ivBytes], b[end:], b[ivBytes:end], nil
}

func open(key, iv, tag, data, aad []byte) ([]byte, error) {
	if len(iv) != ivBytes || len(tag) != tagBytes {
		return nil, errInvalid
	}
	aead, err := newGCM(key)
	if err != nil {
		return nil, err
	}
	b := make([]byte, 0, len(data)+aead.Overhead())
	b = append(b, iv...)
	b = append(b, data...)
	b = append(b, tag...)
	return aead.Open(nil, nil, b, aad)
}

func wrap(key, plain, aad []byte) (WrappedKey, error) {
	iv, tag, data, err := seal(key, plain, aad)
	if err != nil {
		return WrappedKey{}, err
	}
	encode := base64.StdEncoding.EncodeToString
	return WrappedKey{IV: encode(iv), Tag: encode(tag), Ciphertext: encode(data)}, nil
}

func unwrap(key []byte, record WrappedKey, aad []byte) ([]byte, error) {
	encoding := base64.StdEncoding.Strict()
	if len(record.IV) != encoding.EncodedLen(ivBytes) || len(record.Tag) != encoding.EncodedLen(tagBytes) ||
		record.Ciphertext == "" || len(record.Ciphertext) > encoding.EncodedLen(maxPurposeBytes) ||
		strings.ContainsAny(record.Ciphertext, "\r\n") {
		return nil, errInvalid
	}
	iv, e1 := encoding.DecodeString(record.IV)
	tag, e2 := encoding.DecodeString(record.Tag)
	data, e3 := encoding.DecodeString(record.Ciphertext)
	if e1 != nil || e2 != nil || e3 != nil || len(data) > maxPurposeBytes {
		return nil, errInvalid
	}
	return open(key, iv, tag, data, aad)
}

func keyAAD(purpose, kid string) ([]byte, error) {
	if !keyID.MatchString(kid) || (purpose != "jwt" && purpose != "api-token" && purpose != "photo") {
		return nil, errInvalid
	}
	return []byte("assetpilot:keyring:wrapped-key:v1:" + purpose + ":" + kid), nil
}

func WrapPurposeKey(key, root []byte, purpose, kid string) (WrappedKey, error) {
	if len(key) == 0 || len(key) > maxPurposeBytes {
		return WrappedKey{}, errInvalid
	}
	aad, err := keyAAD(purpose, kid)
	if err != nil {
		return WrappedKey{}, err
	}
	return wrap(root, key, aad)
}

func UnwrapPurposeKey(record WrappedKey, root []byte, purpose, kid string) ([]byte, error) {
	aad, err := keyAAD(purpose, kid)
	if err != nil {
		return nil, err
	}
	return unwrap(root, record, aad)
}

// WrapDEK 沿用 photoCryptoCore.ts 的照片金鑰格式，不加入用途金鑰的附加驗證資料。
func WrapDEK(master, dek []byte) (WrappedDEK, error) {
	if len(dek) != keyBytes {
		return WrappedDEK{}, errInvalid
	}
	w, err := wrap(master, dek, nil)
	if err != nil {
		return WrappedDEK{}, err
	}
	return WrappedDEK{IV: w.IV, Tag: w.Tag, Wrapped: w.Ciphertext}, nil
}

func UnwrapDEK(master []byte, w WrappedDEK) ([]byte, error) {
	dek, err := unwrap(master, WrappedKey{IV: w.IV, Tag: w.Tag, Ciphertext: w.Wrapped}, nil)
	if err != nil {
		return nil, err
	}
	if len(dek) != keyBytes {
		clear(dek)
		return nil, errInvalid
	}
	return dek, nil
}

func EncryptPhoto(dek, plain []byte) ([]byte, error) {
	iv, tag, data, err := seal(dek, plain, nil)
	if err != nil {
		return nil, err
	}
	return bytes.Join([][]byte{[]byte(photoMagic), iv, tag, data}, nil), nil
}

func DecryptPhoto(dek, file []byte) ([]byte, error) {
	const start = len(photoMagic)
	const end = start + ivBytes
	if len(file) < end+tagBytes || !bytes.HasPrefix(file, []byte(photoMagic)) {
		return nil, errInvalid
	}
	return open(dek, file[start:end], file[end:end+tagBytes], file[end+tagBytes:], nil)
}
