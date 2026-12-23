package keyring

import (
	"bytes"
	"encoding/base64"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/config"
)

// 子測試沿用 keyringCore.test.ts 與 photoCryptoCore.test.ts 的情境名稱。
// 包裝格式與照片檔案的情境已在 wrapped_test.go。

const (
	testKID  = "k_12345678abcdefgh"
	otherKID = "k_87654321abcdefgh"
)

func b64(b []byte) string { return base64.StdEncoding.EncodeToString(b) }

func TestKeyringCore(t *testing.T) {
	root := randomKey()
	t.Run("root KEK parsing rejects missing, malformed, non-canonical, and wrong-length values", func(t *testing.T) {
		loose := []byte(b64(root)) // 最後一組多出的位元不是 0，Node 重新編碼後會發現不同
		alphabet := "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
		loose[42] = alphabet[strings.IndexByte(alphabet, loose[42])+1]
		for _, c := range []struct{ in, want string }{
			{"", ""},
			{"  ", ""},
			{b64(root), ""},
			{"\ufeff " + b64(root) + "\n", ""},
			{"not base64!", "KEYRING_ROOT_KEK must be base64-encoded"},
			{b64(root) + "=", "KEYRING_ROOT_KEK must be base64-encoded"},
			{b64(root)[:20] + "\n" + b64(root)[20:], "KEYRING_ROOT_KEK must be base64-encoded"},
			{b64(root[:31]), "KEYRING_ROOT_KEK must decode to exactly 32 bytes"},
			{string(loose), "KEYRING_ROOT_KEK must decode to exactly 32 bytes"},
		} {
			got, err := ParseRootKEK(c.in)
			if c.want != "" {
				if err == nil || err.Error() != c.want || got != nil {
					t.Errorf("應為 %q，得到 %v", c.want, err)
				}
				continue
			}
			if err != nil || (strings.TrimSpace(c.in) == "") != (got == nil) || got != nil && !bytes.Equal(got, root) {
				t.Errorf("合法或空白的值處理錯誤：%v", err)
			}
		}
	})
	t.Run("versioned secrets round-trip, including empty plaintext, and bind purpose, kid, and key", func(t *testing.T) {
		for i, p := range Purposes {
			key := randomKey()
			for _, plain := range []string{"", "invoice-驗證碼-123", "webhook-secret"} {
				payload, err := EncryptVersionedSecret(plain, key, p, testKID)
				if err != nil {
					t.Fatal(err)
				}
				if got, err := DecryptVersionedSecret(payload, key, p, testKID); err != nil || got != plain {
					t.Fatalf("%s 內容不同：%v", p, err)
				}
				if kid, ok := VersionedSecretKID(payload); !ok || kid != testKID {
					t.Fatalf("識別碼為 %q", kid)
				}
				for name, bad := range map[string]func() (string, error){
					"用途":  func() (string, error) { return DecryptVersionedSecret(payload, key, Purposes[(i+1)%3], testKID) },
					"金鑰":  func() (string, error) { return DecryptVersionedSecret(payload, randomKey(), p, testKID) },
					"識別碼": func() (string, error) { return DecryptVersionedSecret(payload, key, p, otherKID) },
				} {
					if got, err := bad(); err == nil || got != "" {
						t.Errorf("%s不同仍可解開", name)
					}
				}
			}
		}
	})
	t.Run("versioned secrets reject tampering and malformed encodings", func(t *testing.T) {
		key := randomKey()
		payload, err := EncryptVersionedSecret("sensitive", key, PurposeAPIToken, testKID)
		if err != nil {
			t.Fatal(err)
		}
		for field := 2; field < 5; field++ {
			for _, change := range []func(string) string{
				func(string) string { return "%%%" },
				func(s string) string { return s + "\n" },
				func(s string) string { return s + "=" },
				func(s string) string {
					b, _ := base64.RawURLEncoding.DecodeString(s)
					b[0] ^= 1
					return base64.RawURLEncoding.EncodeToString(b)
				},
			} {
				parts := strings.Split(payload, ".")
				parts[field] = change(parts[field])
				if got, err := DecryptVersionedSecret(strings.Join(parts, "."), key, PurposeAPIToken, testKID); err == nil || got != "" {
					t.Errorf("接受了損壞的第 %d 欄", field)
				}
			}
		}
		for _, old := range []string{"", "iv.tag.ciphertext", "v1.invalid.iv.tag.data", "v2." + testKID + ".a.b.c"} {
			if _, ok := VersionedSecretKID(old); ok {
				t.Errorf("%q 不是新格式", old)
			}
		}
		if _, err := EncryptVersionedSecret("secret", key, PurposeAPIToken, "invalid"); err == nil || err.Error() != "Invalid key id" {
			t.Errorf("應拒絕不合法的識別碼：%v", err)
		}
		for _, n := range []int{0, 4097} {
			if _, err := EncryptVersionedSecret("secret", make([]byte, n), PurposeAPIToken, testKID); err == nil {
				t.Errorf("應拒絕 %d 位元組的金鑰", n)
			}
		}
	})
}

func TestPhotoCryptoCore(t *testing.T) {
	t.Run("明文（無 MAGIC）不被誤判為密文", func(t *testing.T) {
		file, err := EncryptPhoto(NewDEK(), nil)
		if err != nil || !IsEncryptedPhoto(file) {
			t.Fatalf("空白照片的密文應可辨識：%v", err)
		}
		for _, plain := range [][]byte{nil, {0xff, 0xd8, 0xff}, bytes.Repeat([]byte("JPEG"), 20), file[:31]} {
			if IsEncryptedPhoto(plain) {
				t.Errorf("%d 位元組的明文被當成密文", len(plain))
			}
		}
	})
	current, previous := randomKey(), randomKey()
	for _, c := range []struct {
		name, current, previous string
		wantErr                 string
	}{
		{name: "未設定 → 停用、isEnabled = false"},
		{name: "合法 32-byte base64 → 啟用", current: b64(current)},
		{name: "PHOTO_MASTER_KEY_OLD 僅載入為唯讀解包 fallback", current: b64(current), previous: " " + b64(previous) + " "},
		{name: "長度錯誤 → 拋出明確錯誤", current: b64(current[:16]), wantErr: "PHOTO_MASTER_KEY "},
		{name: "PHOTO_MASTER_KEY_OLD 長度錯誤 → 拋出明確錯誤", previous: b64(previous[:16]), wantErr: "PHOTO_MASTER_KEY_OLD "},
		{name: "不可含換行", current: b64(current)[:20] + "\n" + b64(current)[20:], wantErr: "PHOTO_MASTER_KEY "},
	} {
		t.Run(c.name, func(t *testing.T) {
			env := config.FromMap(map[string]string{"PHOTO_MASTER_KEY": c.current, "PHOTO_MASTER_KEY_OLD": c.previous})
			a, e1 := LoadMasterKey(env)
			b, e2 := LoadPreviousMasterKey(env)
			if c.wantErr != "" {
				err := e1
				if err == nil {
					err = e2
				}
				if want := c.wantErr + "解碼後必須為 32 bytes（請用：openssl rand -base64 32）"; err == nil || err.Error() != want {
					t.Fatalf("應為 %q，得到 %v", want, err)
				}
				return
			}
			if e1 != nil || e2 != nil {
				t.Fatal(e1, e2)
			}
			if (a == nil) != (c.current == "") || a != nil && !bytes.Equal(a, current) ||
				(b == nil) != (c.previous == "") || b != nil && !bytes.Equal(b, previous) {
				t.Fatal("載入的主金鑰不同")
			}
		})
	}
}
