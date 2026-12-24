package keyring

import (
	"bytes"
	"context"
	"errors"
)

// Purpose 是金鑰用途，每種用途各自輪替。
type Purpose string

const (
	PurposeJWT      Purpose = "jwt"
	PurposeAPIToken Purpose = "api-token"
	PurposePhoto    Purpose = "photo"
)

// Key 是一把用途金鑰。Secret 是呼叫端自己的副本，用完可以 clear。
type Key struct {
	KID    string
	Secret []byte
}

// ErrUnknownKey 代表沒有這把金鑰、它已經退役，或金鑰環沒有啟用。
// 用 errors.Is 判斷。其他錯誤是資料庫或金鑰環本身有問題，不能當成憑證無效。
var ErrUnknownKey = errors.New("找不到金鑰")

// Ring 對應 lib/keyring.ts 的對外函式。
//
// 正式版每次都會查資料庫，所以要在開始資料庫交易「之前」取得金鑰。
// 在交易裡呼叫會多占一條連線，連線池用滿時會互相等待。
type Ring interface {
	// Enabled 對應 isKeyringEnabled。
	Enabled(ctx context.Context) (bool, error)
	// Active 對應 getActiveKey。金鑰環未啟用，或沒有設定照片金鑰時，ok 為 false。
	Active(ctx context.Context, p Purpose) (key Key, ok bool, err error)
	// ByID 對應 getKeyById，只找使用中與前一把金鑰。找不到時是 ErrUnknownKey。
	ByID(ctx context.Context, p Purpose, kid string) (Key, error)
	// Pending 對應 getPendingKeyById，輪替進行中才有。
	Pending(ctx context.Context, p Purpose, kid string) (Key, error)
	// Legacy 對應 getLegacyKeys：啟用金鑰環以前的資料所用的金鑰，新的在前。
	Legacy(ctx context.Context, p Purpose) ([]Key, error)
}

// Static 是固定在記憶體的金鑰環，給測試使用。零值等於沒有啟用金鑰環。
type Static struct {
	Keys       map[Purpose][]Key // 第一把是使用中的金鑰
	LegacyKeys map[Purpose][]Key
}

func (s Static) Enabled(context.Context) (bool, error) { return len(s.Keys) > 0, nil }

func (s Static) Active(_ context.Context, p Purpose) (Key, bool, error) {
	if len(s.Keys[p]) == 0 {
		return Key{}, false, nil
	}
	return copyKey(s.Keys[p][0]), true, nil
}

func (s Static) ByID(_ context.Context, p Purpose, kid string) (Key, error) {
	for _, k := range s.Keys[p] {
		if k.KID == kid {
			return copyKey(k), nil
		}
	}
	return Key{}, ErrUnknownKey
}

func (s Static) Pending(context.Context, Purpose, string) (Key, error) {
	return Key{}, errors.New("沒有進行中的輪替")
}

func (s Static) Legacy(_ context.Context, p Purpose) ([]Key, error) {
	out := make([]Key, 0, len(s.LegacyKeys[p]))
	for _, k := range s.LegacyKeys[p] {
		out = append(out, copyKey(k))
	}
	return out, nil
}

func copyKey(k Key) Key { return Key{KID: k.KID, Secret: bytes.Clone(k.Secret)} }
