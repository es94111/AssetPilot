package sealed

import (
	"archive/tar"
	"bytes"
	"context"
	"errors"
	"io"
	"maps"
	"net"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"filippo.io/age"

	"github.com/es94111/AssetPilot/server/internal/config"
)

func newKey(t *testing.T) *age.HybridIdentity {
	t.Helper()
	key, err := age.GenerateHybridIdentity()
	if err != nil {
		t.Fatal(err)
	}
	return key
}

func TestRecipient(t *testing.T) {
	t.Parallel()
	key := newKey(t)
	read := func(value string) (*age.HybridRecipient, error) {
		return Recipient(config.FromMap(map[string]string{RecipientVar: value}))
	}
	if r, err := read(" \n"); r != nil || err != nil {
		t.Error("沒有設定時應該是 nil：", r, err)
	}
	if r, err := read("  " + key.Recipient().String() + "\n"); err != nil || r.String() != key.Recipient().String() {
		t.Error("讀不到公鑰：", err)
	}
	for name, value := range map[string]string{
		"舊的公鑰":  "age1ql3z7hjy54pw3hyww5ayyfg7zqgvc7w3j2elw8zmrj2kg5sfn9aqmcac8p",
		"私鑰":    key.String(),
		"少一個字":  strings.TrimSuffix(key.Recipient().String(), key.Recipient().String()[len(key.Recipient().String())-1:]),
		"隨便的文字": "please-change-me",
	} {
		r, err := read(value)
		if r != nil || !errors.Is(err, ErrRecipient) {
			t.Errorf("%s 應該被拒絕：%v", name, err)
		} else if strings.Contains(err.Error(), value) {
			t.Errorf("%s 的錯誤訊息帶出了內容", name)
		}
	}
}

func TestWriteDir(t *testing.T) {
	t.Parallel()
	key, dir := newKey(t), t.TempDir()
	want := map[string]string{
		"assetpilot-secrets.yaml": "JWT_SECRET: synthetic", "volume/.env": "PHOTO_MASTER_KEY=synthetic", "SSL/憑證.key": "synthetic",
		"SSL/\xbe\xcc\xc3\xd2.key": "synthetic", // Big5 的「憑證」，不是 UTF-8
	}
	for name, content := range want {
		file := filepath.Join(dir, name)
		if err := errors.Join(os.MkdirAll(filepath.Dir(file), 0o700), os.WriteFile(file, []byte(content), 0o600)); err != nil {
			t.Fatal(err)
		}
	}
	var out bytes.Buffer
	if err := WriteDir(t.Context(), &out, key.Recipient(), dir); err != nil {
		t.Fatal(err)
	}
	if bytes.Contains(out.Bytes(), []byte("synthetic")) || bytes.Contains(out.Bytes(), []byte(".env")) {
		t.Error("上鎖後仍看得到內容或檔名")
	}
	if _, err := age.Decrypt(bytes.NewReader(out.Bytes()), newKey(t)); err == nil {
		t.Error("別的私鑰不應該打得開")
	}
	r, err := age.Decrypt(&out, key)
	if err != nil {
		t.Fatal(err)
	}
	got := map[string]string{}
	for files := tar.NewReader(r); ; {
		h, err := files.Next()
		if errors.Is(err, io.EOF) {
			break
		}
		if err != nil {
			t.Fatal(err)
		}
		if h.Typeflag == tar.TypeReg {
			b, err := io.ReadAll(files)
			if err != nil {
				t.Fatal(err)
			}
			got[h.Name] = string(b)
		}
	}
	if !maps.Equal(got, want) {
		t.Errorf("還原得到 %v", got)
	}
	if err := WriteDir(t.Context(), io.Discard, key.Recipient(), filepath.Join(dir, "missing")); err == nil {
		t.Error("資料夾不存在時應該失敗")
	}
	empty := t.TempDir()
	if err := os.Mkdir(filepath.Join(empty, "objects"), 0o700); err != nil {
		t.Fatal(err)
	}
	if err := WriteDir(t.Context(), io.Discard, key.Recipient(), empty); !errors.Is(err, ErrEmpty) {
		t.Error("沒有檔案時不能當成已經上鎖：", err)
	}
}

// 寫到一半失敗的檔案一定要打不開，不能被當成完整的備份。
func TestWriteDirIncomplete(t *testing.T) {
	t.Parallel()
	key, dir := newKey(t), t.TempDir()
	if err := os.WriteFile(filepath.Join(dir, "a"), bytes.Repeat([]byte("a"), 1<<20), 0o600); err != nil {
		t.Fatal(err)
	}
	broken := func(what string, content []byte) {
		t.Helper()
		if r, err := age.Decrypt(bytes.NewReader(content), key); err == nil {
			if _, err := io.ReadAll(r); err == nil {
				t.Errorf("%s：不完整的內容被當成完整的", what)
			}
		}
	}
	// 寫到一半才取消，大檔案也要馬上停。
	ctx, cancel := context.WithCancel(t.Context())
	var out bytes.Buffer
	stopping := writerFunc(func(b []byte) (int, error) {
		if out.Len() > 200<<10 {
			cancel()
		}
		return out.Write(b)
	})
	if err := WriteDir(ctx, stopping, key.Recipient(), dir); !errors.Is(err, context.Canceled) || out.Len() > 400<<10 {
		t.Errorf("取消後寫了 %d 位元組：%v", out.Len(), err)
	}
	broken("取消", out.Bytes())

	// 最後一個檔案讀到一半變小。
	out.Reset()
	shrinking := writerFunc(func(b []byte) (int, error) {
		if out.Len() > 200<<10 {
			if err := os.Truncate(filepath.Join(dir, "a"), 0); err != nil {
				t.Error(err)
			}
		}
		return out.Write(b)
	})
	if err := WriteDir(t.Context(), shrinking, key.Recipient(), dir); err == nil {
		t.Error("檔案途中變小時應該失敗")
	}
	broken("變小", out.Bytes())

	out.Reset()
	socket, err := net.Listen("unix", filepath.Join(dir, "s"))
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = socket.Close() }()
	if err := WriteDir(t.Context(), &out, key.Recipient(), dir); err == nil {
		t.Error("遇到特殊檔案時應該失敗，不能默默少一個檔案")
	}
	broken("特殊檔案", out.Bytes())
}

// Kubernetes 掛載的 Secret 用捷徑指到真正的檔案，資料夾本身也可能是捷徑。
func TestWriteDirLinks(t *testing.T) {
	t.Parallel()
	key, dir, alias := newKey(t), t.TempDir(), filepath.Join(t.TempDir(), "alias")
	if err := errors.Join(os.Mkdir(filepath.Join(dir, "..2026"), 0o700), os.WriteFile(filepath.Join(dir, "..2026", "token"), []byte("synthetic"), 0o600),
		os.Symlink("..2026", filepath.Join(dir, "..data")), os.Symlink("..data/token", filepath.Join(dir, "token")), os.Symlink(dir, alias)); err != nil {
		t.Fatal(err)
	}
	var out bytes.Buffer
	if err := WriteDir(t.Context(), &out, key.Recipient(), alias); err != nil {
		t.Fatal(err)
	}
	r, err := age.Decrypt(&out, key)
	if err != nil {
		t.Fatal(err)
	}
	got := map[string]string{}
	for files := tar.NewReader(r); ; {
		h, err := files.Next()
		if errors.Is(err, io.EOF) {
			break
		}
		if err != nil {
			t.Fatal(err)
		}
		got[h.Name] = h.Linkname
	}
	if want := map[string]string{"..2026/": "", "..2026/token": "", "..data": "..2026", "token": "..data/token"}; !maps.Equal(got, want) {
		t.Errorf("得到 %v", got)
	}
}

// 指到資料夾外面、不存在或循環的捷徑要失敗。只存捷徑的話，還原後會少了內容。
func TestWriteDirBrokenLinks(t *testing.T) {
	t.Parallel()
	key, outside := newKey(t), filepath.Join(t.TempDir(), "tls.key")
	if err := os.WriteFile(outside, []byte("synthetic"), 0o600); err != nil {
		t.Fatal(err)
	}
	for name, target := range map[string]string{"外部": outside, "不存在": "missing", "循環": "link"} {
		dir := t.TempDir()
		if err := errors.Join(os.WriteFile(filepath.Join(dir, "readme"), nil, 0o600), os.Symlink(target, filepath.Join(dir, "link"))); err != nil {
			t.Fatal(err)
		}
		var out bytes.Buffer
		err := WriteDir(t.Context(), &out, key.Recipient(), dir)
		if err == nil {
			t.Errorf("%s：應該失敗", name)
		} else if strings.Contains(err.Error(), outside) || strings.Contains(err.Error(), dir) {
			t.Errorf("%s：錯誤訊息帶出完整路徑 %v", name, err)
		}
		if r, err := age.Decrypt(&out, key); err == nil {
			if _, err := io.ReadAll(r); err == nil {
				t.Errorf("%s：留下打得開的內容", name)
			}
		}
	}
}

// 檔名與捷徑目標都不是 UTF-8、接起來卻剛好是的時候，也要原樣保留。
func TestWriteDirSplitCharacters(t *testing.T) {
	t.Parallel()
	key, dir := newKey(t), t.TempDir()
	name, target := "a\xe6", "\x86\x91"
	if err := errors.Join(os.WriteFile(filepath.Join(dir, target), []byte("synthetic"), 0o600), os.Symlink(target, filepath.Join(dir, name))); err != nil {
		t.Fatal(err)
	}
	var out bytes.Buffer
	if err := WriteDir(t.Context(), &out, key.Recipient(), dir); err != nil {
		t.Fatal(err)
	}
	r, err := age.Decrypt(&out, key)
	if err != nil {
		t.Fatal(err)
	}
	found := false
	for files := tar.NewReader(r); ; {
		h, err := files.Next()
		if errors.Is(err, io.EOF) {
			break
		}
		if err != nil {
			t.Fatal(err)
		}
		if h.Typeflag == tar.TypeSymlink {
			found = h.Name == name && h.Linkname == target && h.Format == tar.FormatGNU
		}
	}
	if !found {
		t.Error("捷徑沒有用 GNU 格式原樣保留")
	}
}

type writerFunc func([]byte) (int, error)

func (f writerFunc) Write(b []byte) (int, error) { return f(b) }
