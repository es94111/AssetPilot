package backup

import (
	"bytes"
	"errors"
	"strings"
	"testing"
)

func TestValidPassphrase(t *testing.T) {
	for _, s := range []string{strings.Repeat("字", 16), strings.Repeat("🙂", 256), strings.Repeat("a", 1024)} {
		if !ValidPassphrase(s) {
			t.Error("拒絕合法密語")
		}
	}
	for _, s := range []string{strings.Repeat(" ", 20), strings.Repeat("🙂", 15), strings.Repeat("a", 1025), strings.Repeat("🙂", 257), strings.Repeat("a", 16) + "\n", strings.Repeat("a", 16) + "\xff"} {
		if ValidPassphrase(s) {
			t.Error("接受格式不符的密語")
		}
	}
}

func TestArchiveRoundTrip(t *testing.T) {
	const phrase = "  synthetic snapshot only  "
	const text = "測試備份\x00🙂"
	file, err := EncryptArchive("\ufeff"+text, phrase)
	if err != nil {
		t.Fatal(err)
	}
	if !bytes.HasPrefix(file, []byte("APB1")) || len(file) != 48+3+len(text) {
		t.Fatal("檔頭或長度錯誤")
	}
	if got, err := DecryptArchive(file, phrase); err != nil || got != text {
		t.Fatal("備份內容或 BOM 處理錯誤")
	}
	if got, err := DecryptArchive(file, strings.TrimSpace(phrase)); !errors.Is(err, ErrDecryption) || got != "" {
		t.Fatal("不同密語應拒絕")
	}
	if _, err := DecryptArchive(file[:48], phrase); !errors.Is(err, ErrInvalidFile) {
		t.Fatal("過短檔案應拒絕")
	}
	wrongVersion := bytes.Clone(file)
	wrongVersion[3] = '2'
	if _, err := DecryptArchive(wrongVersion, phrase); !errors.Is(err, ErrUnsupportedVersion) {
		t.Fatal("未知版本應拒絕")
	}
	if got, err := DecryptSnapshot([][]byte{file, file[:len(file)-1]}, phrase); !errors.Is(err, ErrDecryption) || got != nil {
		t.Fatal("同批檔案截斷，不可回傳部分結果")
	}
	other := bytes.Clone(file)
	other[4] ^= 1
	if got, err := DecryptSnapshot([][]byte{file, other}, phrase); !errors.Is(err, ErrDecryption) || got != nil {
		t.Fatal("不同快照不得共用衍生金鑰")
	}
}
