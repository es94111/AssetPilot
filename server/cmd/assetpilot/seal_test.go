package main

import (
	"archive/tar"
	"bytes"
	"errors"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"filippo.io/age"

	"github.com/es94111/AssetPilot/server/internal/sealed"
)

func TestSeal(t *testing.T) {
	key, err := age.GenerateHybridIdentity()
	if err != nil {
		t.Fatal(err)
	}
	from, output := t.TempDir(), filepath.Join(t.TempDir(), "secrets.tar.age")
	if err := os.WriteFile(filepath.Join(from, "app-secrets.yaml"), []byte("JWT_SECRET: synthetic"), 0o600); err != nil {
		t.Fatal(err)
	}
	run := func(want int, args ...string) string {
		t.Helper()
		var out, errs bytes.Buffer
		if got := runCommand(t.Context(), append([]string{"backup:seal"}, args...), &out, &errs); got != want {
			t.Fatalf("結束代碼是 %d，應為 %d：%s%s", got, want, &out, &errs)
		}
		return out.String() + errs.String()
	}
	missing := func(why string) {
		t.Helper()
		if _, err := os.Stat(output); !errors.Is(err, fs.ErrNotExist) {
			t.Errorf("%s 不該留下檔案：%v", why, err)
		}
	}

	t.Setenv(sealed.RecipientVar, "")
	run(1, "--input="+from, "--output="+output)
	missing("沒有公鑰")
	t.Setenv(sealed.RecipientVar, key.String())
	if out := run(1, "--input="+from, "--output="+output); strings.Contains(out, key.String()) {
		t.Error("把私鑰印了出來")
	}
	missing("公鑰無效")
	t.Setenv(sealed.RecipientVar, key.Recipient().String())
	if out := run(1, "--input="+from); !strings.Contains(out, "用法") {
		t.Error("參數不完整時應該說明用法：", out)
	}
	run(1, "--input="+filepath.Join(from, "missing"), "--output="+output)
	missing("讀不到資料夾")

	run(0, "--input="+from, "--output="+output)
	b, err := os.ReadFile(output)
	if err != nil || bytes.Contains(b, []byte("synthetic")) || bytes.Contains(b, []byte("app-secrets")) {
		t.Fatal("沒有上鎖：", err)
	}
	r, err := age.Decrypt(bytes.NewReader(b), key)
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
		if h.Name == "app-secrets.yaml" {
			content, err := io.ReadAll(files)
			found = err == nil && string(content) == "JWT_SECRET: synthetic"
		}
	}
	if !found {
		t.Error("打開後少了檔案")
	}
	// 已經有檔案時不能蓋掉，那可能是唯一的一份。
	run(1, "--input="+from, "--output="+output)
	if again, err := os.ReadFile(output); err != nil || !bytes.Equal(again, b) {
		t.Error("蓋掉了原本的檔案：", err)
	}
}
