package keyring

import (
	"bytes"
	"testing"
)

func TestPurposeKey(t *testing.T) {
	root := bytes.Repeat([]byte{1}, 32)
	const kid = "k_fixture_1"
	for _, n := range []int{1, 32, 4096} {
		key := bytes.Repeat([]byte{2}, n)
		w, err := WrapPurposeKey(key, root, "api-token", kid)
		if err != nil {
			t.Fatal(err)
		}
		if got, err := UnwrapPurposeKey(w, root, "api-token", kid); err != nil || !bytes.Equal(got, key) {
			t.Fatal("用途金鑰內容不同")
		}
		if got, err := UnwrapPurposeKey(w, root, "jwt", kid); err == nil || got != nil {
			t.Fatal("不可跨用途讀取")
		}
		w.Ciphertext += "\n"
		if got, err := UnwrapPurposeKey(w, root, "api-token", kid); err == nil || got != nil {
			t.Fatal("不可接受多餘換行")
		}
	}
	for _, n := range []int{0, 4097} {
		if _, err := WrapPurposeKey(make([]byte, n), root, "api-token", kid); err == nil {
			t.Fatal("用途金鑰長度有誤")
		}
	}
	if _, err := WrapPurposeKey(root, root[:16], "photo", kid); err == nil {
		t.Fatal("主金鑰必須為 32 位元組")
	}
	if _, err := WrapPurposeKey(root, root, "photo", "k_short"); err == nil {
		t.Fatal("應拒絕不合法的金鑰識別碼")
	}
}

func TestPhotoRoundTrip(t *testing.T) {
	master := bytes.Repeat([]byte{3}, 32)
	dek := bytes.Repeat([]byte{4}, 32)
	wrapped, err := WrapDEK(master, dek)
	if err != nil {
		t.Fatal(err)
	}
	key, err := UnwrapDEK(master, wrapped)
	if err != nil || !bytes.Equal(key, dek) {
		t.Fatal("照片金鑰不同")
	}
	if got, err := UnwrapDEK(dek, wrapped); err == nil || got != nil {
		t.Fatal("應拒絕錯誤主金鑰")
	}
	for _, plain := range [][]byte{nil, {0xff, 0, 1, 2}} {
		file, err := EncryptPhoto(dek, plain)
		if err != nil || len(file) != 32+len(plain) || !bytes.HasPrefix(file, []byte("APX1")) {
			t.Fatal("照片檔案格式錯誤")
		}
		if got, err := DecryptPhoto(key, file); err != nil || !bytes.Equal(got, plain) {
			t.Fatal("照片內容不同")
		}
		if got, err := DecryptPhoto(key, file[:31]); err == nil || got != nil {
			t.Fatal("應拒絕不完整檔案")
		}
		for _, offset := range []int{0, 4, 16, len(file) - 1} {
			bad := bytes.Clone(file)
			bad[offset] ^= 1
			if got, err := DecryptPhoto(key, bad); err == nil || got != nil {
				t.Fatal("損壞的照片不可回傳內容")
			}
		}
	}
}
