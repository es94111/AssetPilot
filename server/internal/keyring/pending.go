package keyring

import (
	"context"
	"crypto/rand"
	"encoding/base64"
	"errors"

	"github.com/es94111/AssetPilot/server/internal/dbq"
)

const selfTest = "assetpilot-key-rotation-self-test"

// NewPending 對應 prepareKeyRotation 產生金鑰的部分：建立一把新的用途金鑰，用 root KEK 包好，
// 並確認包好的內容解得開、也能加解密。只回傳要寫進 keyring_keys 的資料列，不寫資料庫。
//
// 會讀取金鑰環，要在資料庫交易「之前」呼叫。
func (d *DB) NewPending(ctx context.Context, p Purpose) (dbq.KeyringInsertKeyParams, error) {
	var none dbq.KeyringInsertKeyParams
	enabled, err := d.Enabled(ctx)
	if err != nil {
		return none, err
	}
	if !enabled {
		return none, unknownKey("Keyring is not enabled")
	}
	root, err := d.requireRootKEK()
	if err != nil {
		return none, err
	}
	var id [12]byte
	rand.Read(id[:])
	kid := "k_" + base64.RawURLEncoding.EncodeToString(id[:])
	secret := randomKey()
	defer clear(secret)
	w, err := WrapPurposeKey(secret, root, string(p), kid)
	if err != nil {
		return none, err
	}
	unwrapped, err := UnwrapPurposeKey(w, root, string(p), kid)
	if err != nil {
		return none, err
	}
	defer clear(unwrapped)
	if err := Probe(selfTest, Key{KID: kid, Secret: unwrapped}, p); err != nil {
		return none, err
	}
	return dbq.KeyringInsertKeyParams{
		Kid: kid, Purpose: string(p), WrappedKey: w.Ciphertext, WrapIv: w.IV, WrapTag: w.Tag,
		Status: "pending", AcceptLegacy: 0, CreatedAt: d.o.Now().UnixMilli(),
	}, nil
}

// Probe 用這把金鑰加密再解開一次 text，確認它真的能用。
func Probe(text string, key Key, p Purpose) error {
	sealed, err := EncryptVersionedSecret(text, key.Secret, p, key.KID)
	if err != nil {
		return err
	}
	plain, err := DecryptVersionedSecret(sealed, key.Secret, p, key.KID)
	if err == nil && plain != text {
		err = errors.New("用途金鑰自我測試未通過")
	}
	return err
}
