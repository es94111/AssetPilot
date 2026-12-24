package backup

import (
	"bytes"
	"crypto/aes"
	"crypto/cipher"
	"errors"
	"io"
	"math/rand/v2"
	"os"
	"strings"
	"testing"
	"testing/iotest"
	"time"
)

const testPhrase = "fixture archive 密語 with outside spaces "

func readAll(t testing.TB, source SQLSource) string {
	t.Helper()
	r, err := source()
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = r.Close() }()
	b, err := io.ReadAll(r)
	if err != nil {
		t.Fatal(err)
	}
	return string(b)
}

func tempFile(t testing.TB) *os.File {
	t.Helper()
	f, err := os.CreateTemp(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = f.Close() })
	return f
}

// 分段加密的結果要和標準庫一次算完的完全相同。
func TestStreamMatchesStandardGCM(t *testing.T) {
	t.Parallel()
	random := rand.NewChaCha8([32]byte{1})
	fill := func(n int) []byte { b := make([]byte, n); _, _ = random.Read(b); return b }
	for _, size := range []int{0, 1, 15, 16, 17, gcmChunk - 1, gcmChunk, gcmChunk + 1, 3*gcmChunk + 5, 5 * gcmChunk} {
		for _, aad := range []int{0, 4, 16, 32, 33} {
			block, err := aes.NewCipher(fill(32))
			if err != nil {
				t.Fatal(err)
			}
			header, plain := fill(aad), fill(size)
			nonce := fill(12)
			gcm, err := cipher.NewGCM(block)
			if err != nil {
				t.Fatal(err)
			}
			sealed := gcm.Seal(nil, nonce, plain, header)
			want := bytes.Join([][]byte{header, sealed[size:], sealed[:size]}, nil)

			stream, err := newGCMStream(block, nonce, header)
			if err != nil {
				t.Fatal(err)
			}
			f := tempFile(t)
			w, err := newSealWriter(f, stream, header)
			if err != nil {
				t.Fatal(err)
			}
			if _, err := io.CopyBuffer(struct{ io.Writer }{w}, struct{ io.Reader }{bytes.NewReader(plain)}, make([]byte, 5000)); err != nil {
				t.Fatal(err)
			}
			if err := w.Close(); err != nil {
				t.Fatal(err)
			}
			got, err := os.ReadFile(f.Name())
			if err != nil || !bytes.Equal(got, want) {
				t.Fatalf("內容 %d、檔頭 %d 位元組：密文或標籤和標準庫不同 %v", size, aad, err)
			}
			source, err := openSealed(bytes.NewReader(want), int64(len(want)), block, nonce, header, int64(aad))
			if err != nil || readAll(t, source) != string(plain) || readAll(t, source) != string(plain) {
				t.Fatalf("內容 %d、檔頭 %d 位元組：解不開標準庫的密文 %v", size, aad, err)
			}
		}
	}
}

func TestArchiveStream(t *testing.T) {
	t.Parallel()
	sql := strings.Repeat("INSERT 測試🙂'';\n", 9000)
	key, err := newArchiveKey(testPhrase)
	if err != nil {
		t.Fatal(err)
	}
	f := tempFile(t)
	if err := key.encrypt(f, func(w io.Writer) error { _, err := io.WriteString(w, sql); return err }); err != nil {
		t.Fatal(err)
	}
	file, err := os.ReadFile(f.Name())
	if err != nil {
		t.Fatal(err)
	}
	if got, err := DecryptArchive(file, testPhrase); err != nil || got != sql {
		t.Fatal("原本的解密函式讀不回串流加密的檔案", err)
	}
	old, err := EncryptArchive(sql, testPhrase)
	if err != nil {
		t.Fatal(err)
	}
	open := func(b []byte, phrase string) (SQLSource, error) {
		return OpenArchive(bytes.NewReader(b), int64(len(b)), phrase)
	}
	source, err := open(old, testPhrase)
	if err != nil || readAll(t, source) != sql {
		t.Fatal("串流解密讀不回原本的檔案", err)
	}
	changed := func(i int, c byte) []byte { b := bytes.Clone(file); b[i] ^= c; return b }
	invalid, err := EncryptArchive("ok", testPhrase)
	if err != nil {
		t.Fatal(err)
	}
	for name, c := range map[string]struct {
		file   []byte
		phrase string
		want   error
	}{
		"密語不同":  {file, strings.TrimSpace(testPhrase), ErrDecryption},
		"檔頭被改":  {changed(5, 1), testPhrase, ErrDecryption},
		"nonce": {changed(20, 1), testPhrase, ErrDecryption},
		"標籤被改":  {changed(32, 1), testPhrase, ErrDecryption},
		"內容被改":  {changed(gcmChunk+100, 1), testPhrase, ErrDecryption},
		"最後一個字": {changed(len(file)-1, 1), testPhrase, ErrDecryption},
		"截斷":    {file[:len(file)-1], testPhrase, ErrDecryption},
		"截掉一段":  {file[:overhead+gcmChunk], testPhrase, ErrDecryption},
		"多一個字":  {append(bytes.Clone(file), 0), testPhrase, ErrDecryption},
		"太短":    {invalid[:overhead], testPhrase, ErrInvalidFile},
		"不是備份":  {[]byte(strings.Repeat("x", 100)), testPhrase, ErrInvalidFile},
		"新版格式":  {changed(3, '1'^'9'), testPhrase, ErrUnsupportedVersion},
		"空檔案":   {nil, testPhrase, ErrInvalidFile},
	} {
		if source, err := open(c.file, c.phrase); !errors.Is(err, c.want) || source != nil {
			t.Errorf("%s：得到 %v，應為 %v", name, err, c.want)
		}
	}
	// 解得開但不是 UTF-8，和 Node 一樣視為解密失敗。
	if err := key.encrypt(tempReset(t, f), func(w io.Writer) error { _, err := w.Write([]byte("abc\xff")); return err }); err != nil {
		t.Fatal(err)
	}
	info, _ := f.Stat()
	if _, err := OpenArchive(f, info.Size(), testPhrase); !errors.Is(err, ErrDecryption) {
		t.Error("不是 UTF-8 應拒絕：", err)
	}
}

func tempReset(t testing.TB, f *os.File) *os.File {
	t.Helper()
	if err := errors.Join(f.Truncate(0), func() error { _, err := f.Seek(0, io.SeekStart); return err }()); err != nil {
		t.Fatal(err)
	}
	return f
}

func TestValidUTF8(t *testing.T) {
	t.Parallel()
	text := strings.Repeat("a測🙂é", 20000)
	for want, list := range map[bool][]string{true: {"", "a", text, "x" + text, "xy" + text}, false: {text + "\xf0\x9f", "\xff", text[:1] + text[2:], "a\xe6\xb8"}} {
		for _, s := range list {
			for name, wrap := range map[string]func(io.Reader) io.Reader{"整段": func(r io.Reader) io.Reader { return r }, "逐位元組": iotest.OneByteReader, "同時回傳結尾": iotest.DataErrReader} {
				if len(s) > 1000 && name == "逐位元組" {
					continue
				}
				got, err := validUTF8(func() (io.ReadCloser, error) { return io.NopCloser(wrap(strings.NewReader(s))), nil })
				if err != nil || got != want {
					t.Errorf("%s，長度 %d：得到 %t %v", name, len(s), got, err)
				}
			}
		}
	}
}

func TestArchiveName(t *testing.T) {
	t.Parallel()
	name := archiveName("before-restore", time.Date(2026, 12, 23, 23, 5, 6, 0, time.FixedZone("", 8*3600)))
	if !strings.HasPrefix(name, "before-restore-20261223150506-") || !beforeRestoreName.MatchString(name) {
		t.Error(name)
	}
}
