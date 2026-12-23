package main

import (
	"log/slog"
	"math"
	"os"
	"path/filepath"
	"runtime/debug"
	"strings"
	"testing"
)

func fakeRoot(t *testing.T, files map[string]string) string {
	t.Helper()
	root := t.TempDir()
	for name, content := range files {
		file := filepath.Join(root, name)
		if err := os.MkdirAll(filepath.Dir(file), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(file, []byte(content+"\n"), 0o600); err != nil {
			t.Fatal(err)
		}
	}
	return root
}

func TestContainerMemory(t *testing.T) {
	const own, mb = "proc/self/cgroup", 1 << 20
	for name, c := range map[string]struct {
		files map[string]string
		want  int64
	}{
		"不在容器裡":         {nil, 0},
		"第 2 版":         {map[string]string{own: "0::/", "sys/fs/cgroup/memory.max": "536870912"}, 512 * mb},
		"第 2 版沒有上限":     {map[string]string{own: "0::/", "sys/fs/cgroup/memory.max": "max"}, 0},
		"看得到主機的路徑":      {map[string]string{own: "0::/docker/abc", "sys/fs/cgroup/memory.max": "1073741824"}, 1024 * mb},
		"上層的限制比較小":      {map[string]string{own: "0::/a/b", "sys/fs/cgroup/a/b/memory.max": "max", "sys/fs/cgroup/a/memory.max": "268435456"}, 256 * mb},
		"第 1 版":         {map[string]string{own: "5:cpu,cpuacct:/x\n4:memory:/", "sys/fs/cgroup/memory/memory.limit_in_bytes": "2147483648"}, 2048 * mb},
		"第 1 版沒有上限":     {map[string]string{own: "4:memory:/", "sys/fs/cgroup/memory/memory.limit_in_bytes": "9223372036854771712"}, 0},
		"第 1 版沒有記憶體控制器": {map[string]string{own: "5:cpu:/", "sys/fs/cgroup/memory/memory.limit_in_bytes": "1048576"}, 0},
	} {
		got, ok := containerMemory(fakeRoot(t, c.files))
		if ok != (c.want != 0) || ok && got != c.want {
			t.Errorf("%s：得到 %d %v，應為 %d", name, got, ok, c.want)
		}
	}
}

func TestLimitMemory(t *testing.T) {
	old := debug.SetMemoryLimit(math.MaxInt64)
	t.Cleanup(func() { debug.SetMemoryLimit(old) })
	current := func() int64 { return debug.SetMemoryLimit(-1) }
	root := fakeRoot(t, map[string]string{"proc/self/cgroup": "0::/", "sys/fs/cgroup/memory.max": "1073741824"})
	var out strings.Builder
	log := slog.New(slog.NewTextHandler(&out, nil))

	limitMemory(log, t.TempDir())
	if current() != math.MaxInt64 || out.Len() != 0 {
		t.Errorf("沒有上限時不應更改：%d %s", current(), &out)
	}
	limitMemory(log, root)
	if current() != 768<<20 || !strings.Contains(out.String(), "container_mb=1024 go_mb=768") {
		t.Errorf("1 GB 的容器得到 %d：%s", current(), &out)
	}
	// 執行環境的 GOMEMLIMIT 在程式開始前就生效，等於已經有值。
	debug.SetMemoryLimit(100 << 20)
	limitMemory(log, root)
	if current() != 100<<20 {
		t.Errorf("部署者指定的 GOMEMLIMIT 被改成 %d", current())
	}
}
