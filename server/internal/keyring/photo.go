package keyring

import (
	"bytes"
	"crypto/rand"
	"encoding/base64"
	"fmt"

	"github.com/es94111/AssetPilot/server/internal/config"
)

// LoadMasterKey 對應 photoCryptoCore.ts 的 loadMasterKey。
// 沒有設定時回傳 nil，代表金鑰環未啟用時照片不加密。
func LoadMasterKey(env config.Env) ([]byte, error) {
	return loadMasterKey(env, "PHOTO_MASTER_KEY")
}

// LoadPreviousMasterKey 對應 loadPreviousMasterKey。只用來解開舊的 DEK，不能拿來包裝新的。
func LoadPreviousMasterKey(env config.Env) ([]byte, error) {
	return loadMasterKey(env, "PHOTO_MASTER_KEY_OLD")
}

func loadMasterKey(env config.Env, name string) ([]byte, error) {
	raw := trim(env.Get(name))
	if raw == "" {
		return nil, nil
	}
	key, ok := decodeExact(base64.StdEncoding, raw)
	if !ok || len(key) != keyBytes {
		return nil, fmt.Errorf("%s 解碼後必須為 %d bytes（請用：openssl rand -base64 32）", name, keyBytes)
	}
	return key, nil
}

// IsEncryptedPhoto 對應 isEncryptedBlob。沒有標頭的是啟用加密以前的明文照片。
func IsEncryptedPhoto(file []byte) bool {
	return len(file) >= len(photoMagic)+ivBytes+tagBytes && bytes.HasPrefix(file, []byte(photoMagic))
}

// NewDEK 對應 generateDek。
func NewDEK() []byte { return randomKey() }

func randomKey() []byte {
	b := make([]byte, keyBytes)
	rand.Read(b)
	return b
}
