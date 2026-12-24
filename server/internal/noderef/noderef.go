// Package noderef 執行 Node 參考版本的程式，給對照測試與 cmd/schema 使用。
//
// 參考版本是最後一個含 Node 伺服器的提交，由 tools/node-reference.mjs 準備，之後不再更新。
// 找不到時一定失敗，不會略過。正式程式不可匯入這個套件。
package noderef

import (
	"context"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"sync"
)

const (
	dirEnv = "NODE_REFERENCE_DIR"
	binEnv = "NODE_REFERENCE_BIN"
)

type paths struct{ repository, reference string }

type tb interface {
	Helper()
	Fatal(...any)
}

// Command 準備執行 server/testdata 的 script。工作目錄是參考版本，因為 Node 從工作目錄尋找
// lib/pgSyncWorker.cjs，找不到時會一直等待。script 匯入的 lib、app 與套件也都來自參考版本。
// 呼叫端可以改 Env、Stdin 等欄位，不要改 Dir。
func Command(t tb, ctx context.Context, script string, args ...string) *exec.Cmd { //nolint:revive // 和其他測試輔助函式一樣，t 放第一個。
	t.Helper()
	cmd, err := New(ctx, script, args...)
	if err != nil {
		t.Fatal(err)
	}
	return cmd
}

// Dir 回傳參考版本的資料夾，給讀取 Node 原始碼的測試使用。
func Dir(t tb) string {
	t.Helper()
	at, err := locate()
	if err != nil {
		t.Fatal(err)
	}
	return at.reference
}

// New 是不需要測試的 Command。
func New(ctx context.Context, script string, args ...string) (*exec.Cmd, error) {
	at, err := locate()
	if err != nil {
		return nil, err
	}
	node, err := findNode()
	if err != nil {
		return nil, err
	}
	testdata := filepath.Join(at.repository, "server", "testdata")
	// nosemgrep: go.lang.security.audit.dangerous-exec-command.dangerous-exec-command -- 執行檔由開發者指定，只在測試使用
	cmd := exec.CommandContext(ctx, node, append([]string{
		"--experimental-transform-types",
		"--import", filepath.Join(testdata, "reference-hooks.mjs"),
		"--import", filepath.Join(at.reference, "tests", "setup", "register.mjs"),
		filepath.Join(testdata, filepath.FromSlash(script)),
	}, args...)...)
	cmd.Dir = at.reference
	return cmd, nil
}

// 有些測試會切換工作目錄，所以只在第一次尋找。
var locate = sync.OnceValues(func() (paths, error) {
	repository, err := os.Getwd()
	if err != nil {
		return paths{}, err
	}
	for {
		if _, err := os.Stat(filepath.Join(repository, "server", "testdata", "reference.mjs")); err == nil {
			break
		}
		parent := filepath.Dir(repository)
		if parent == repository {
			return paths{}, errors.New("請在 AssetPilot 的工作樹內執行")
		}
		repository = parent
	}
	dir := os.Getenv(dirEnv)
	if dir == "" {
		dir = filepath.Join(repository, ".node-reference")
	}
	if !filepath.IsAbs(dir) {
		return paths{}, fmt.Errorf("%s 要填完整路徑，現在是 %q", dirEnv, dir)
	}
	// 標記檔由 tools/node-reference.mjs 在套件裝好之後寫入，路徑和 testdata/reference.mjs 相同。
	if _, err := os.Stat(filepath.Join(dir, "node_modules", ".assetpilot-reference")); err != nil {
		return paths{}, fmt.Errorf("找不到 Node 參考版本：%s\n請在儲存庫根目錄執行 node tools/node-reference.mjs，或用 %s 指定已經準備好的資料夾", dir, dirEnv)
	}
	return paths{repository, dir}, nil
})

var findNode = sync.OnceValues(func() (string, error) {
	name := os.Getenv(binEnv)
	if name == "" {
		name = "node"
	}
	node, err := exec.LookPath(name)
	if err != nil {
		return "", fmt.Errorf("找不到 Node 24，可以用 %s 指定執行檔：%w", binEnv, err)
	}
	// nosemgrep: go.lang.security.audit.dangerous-exec-command.dangerous-exec-command -- 同上
	version, err := exec.Command(node, "--version").Output()
	if err != nil {
		return "", err
	}
	if !strings.HasPrefix(string(version), "v24.") {
		return "", fmt.Errorf("參考版本要用 Node 24，%s 是 %s。請用 %s 指定 Node 24 的執行檔", node, strings.TrimSpace(string(version)), binEnv)
	}
	return node, nil
})
