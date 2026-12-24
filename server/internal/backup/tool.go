package backup

import (
	"bytes"
	"context"
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"syscall"
	"time"
)

// tool 是一次外部程式的執行。密碼只能放在 env，args 會出現在程序清單。env 裡沒有值的項目不會傳過去。
type tool struct {
	name, path string // path 是搜尋執行檔的 PATH
	args, env  []string
	limit      time.Duration
}

var errToolMissing = errors.New("找不到執行檔")

const maxToolOutput = 32 << 20

// runTool 執行到結束並回傳標準輸出。錯誤輸出直接丟掉，裡面可能有連線資訊。
//
// 取消或逾時時先送 SIGTERM，讓程式移除自己的鎖與暫存檔，15 秒後還沒結束就強制終止。
func runTool(ctx context.Context, t tool) ([]byte, error) {
	file, err := findTool(t.name, t.path)
	if err != nil {
		return nil, err
	}
	ctx, cancel := context.WithTimeout(ctx, t.limit)
	defer cancel()
	// nosemgrep: go.lang.security.audit.dangerous-exec-command.dangerous-exec-command -- 執行檔由 findTool 依部署設定找出，參數不經過 shell
	cmd := exec.CommandContext(ctx, file, t.args...)
	cmd.Env = slices.DeleteFunc(slices.Clone(t.env), func(v string) bool { return strings.HasSuffix(v, "=") })
	cmd.Cancel = func() error { return cmd.Process.Signal(syscall.SIGTERM) }
	cmd.WaitDelay = 15 * time.Second
	out := &limitedBuffer{}
	cmd.Stdout = out
	if err := cmd.Run(); err != nil {
		return nil, err
	}
	return out.b.Bytes(), nil
}

func exitCode(err error) int {
	var exit *exec.ExitError
	if errors.As(err, &exit) {
		return exit.ExitCode()
	}
	return -1
}

func findTool(name, path string) (string, error) {
	candidates := []string{name}
	if !strings.ContainsRune(name, filepath.Separator) {
		candidates = nil
		for _, dir := range filepath.SplitList(path) {
			if filepath.IsAbs(dir) {
				candidates = append(candidates, filepath.Join(dir, name))
			}
		}
	}
	for _, file := range candidates {
		if info, err := os.Stat(file); err == nil && info.Mode().IsRegular() && info.Mode()&0o111 != 0 {
			return file, nil
		}
	}
	return "", errToolMissing
}

// limitedBuffer 不內嵌 bytes.Buffer，否則 io.Copy 會改用它的 ReadFrom 而跳過上限。
type limitedBuffer struct{ b bytes.Buffer }

func (l *limitedBuffer) Write(p []byte) (int, error) {
	if l.b.Len()+len(p) > maxToolOutput {
		return 0, errors.New("外部程式的輸出過大")
	}
	return l.b.Write(p)
}
