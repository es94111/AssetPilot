package backup

import (
	"encoding/json"
	"errors"
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"
)

// buildFakeTools 編譯 testdata/faketools。另外編譯成一般的執行檔，競態檢查時才不會每次啟動都要等。
var buildFakeTools = sync.OnceValues(func() (file string, err error) {
	if fakeToolsDir, err = os.MkdirTemp("", "assetpilot-faketools-"); err != nil {
		return "", err
	}
	file = filepath.Join(fakeToolsDir, "faketools")
	out, err := exec.Command("go", "build", "-o", file, "./testdata/faketools").CombinedOutput()
	if err != nil {
		return "", errors.New(string(out))
	}
	return file, nil
})

var fakeToolsDir string

func TestMain(m *testing.M) {
	code := m.Run()
	if fakeToolsDir != "" {
		_ = os.RemoveAll(fakeToolsDir)
	}
	os.Exit(code)
}

// fakeTools 回傳放了假的 restic 和 pg_dump 的資料夾，當成 PATH 使用。
func fakeTools(t testing.TB) string {
	t.Helper()
	file, err := buildFakeTools()
	if err != nil {
		t.Fatal("無法編譯假的執行檔：", err)
	}
	dir := t.TempDir()
	for _, name := range []string{"restic", "pg_dump"} {
		if err := os.Symlink(file, filepath.Join(dir, name)); err != nil {
			t.Fatal(err)
		}
	}
	return dir
}

type fakeSnapshot struct {
	ID    string    `json:"id"`
	Time  time.Time `json:"time"`
	Paths []string  `json:"paths"`
	Tags  []string  `json:"tags"`
}

// fakeRepo 的檔案：log 是每次執行的參數，snapshots 是快照，stop-<指令> 讓該指令停住，
// fail-<指令> 的內容是該指令要回傳的錯誤碼，只用一次。
type fakeRepo string

func (r fakeRepo) path(name string) string { return filepath.Join(string(r), name) }

func (r fakeRepo) list() (list []fakeSnapshot) {
	b, err := os.ReadFile(r.path("snapshots"))
	if err == nil {
		err = json.Unmarshal(b, &list)
	}
	if err != nil && !errors.Is(err, fs.ErrNotExist) {
		panic(err)
	}
	return list
}

func (r fakeRepo) save(list []fakeSnapshot) error {
	b, err := json.Marshal(list)
	return errors.Join(err, os.WriteFile(r.path("snapshots"), b, 0o600))
}

func (s fakeSnapshot) has(filter string) bool {
	for tag := range strings.SplitSeq(filter, ",") {
		if !slices.Contains(s.Tags, tag) {
			return false
		}
	}
	return true
}
