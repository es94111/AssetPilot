package main

import (
	"bytes"
	"os"
	"os/exec"
	"path/filepath"
	"testing"
)

// 雙站比對用的測試能力只能存在於加上 parity 標籤的測試版。
// 這裡真的建置兩種執行檔，用測試版當對照組，證明檢查方式有效。
func TestReleaseBinaryHasNoTestStation(t *testing.T) {
	build := func(tags string) []byte {
		out := filepath.Join(t.TempDir(), "assetpilot")
		cmd := exec.CommandContext(t.Context(), "go", "build", "-tags", tags, "-o", out, ".")
		if text, err := cmd.CombinedOutput(); err != nil {
			t.Fatalf("go build -tags %q：%v\n%s", tags, err, text)
		}
		b, err := os.ReadFile(out)
		if err != nil {
			t.Fatal(err)
		}
		return b
	}
	release, station := build(""), build("parity")
	for _, marker := range []string{"PARITY_", "X-Parity-Route", "internal/station", "parity-probe", "ids.Observe"} {
		if !bytes.Contains(station, []byte(marker)) {
			t.Errorf("測試版沒有 %s，這項檢查抓不到問題", marker)
		}
		if bytes.Contains(release, []byte(marker)) {
			t.Errorf("正式執行檔不應包含 %s", marker)
		}
	}
}
