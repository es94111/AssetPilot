package main

import (
	"log/slog"
	"math"
	"os"
	"path/filepath"
	"runtime/debug"
	"strconv"
	"strings"
)

// goMemoryShare 是容器記憶體分給 Go 的比例，其餘留給備份時的 restic 與 pg_dump，以及執行檔本身。
const goMemoryShare = 0.75

// limitMemory 依容器的記憶體上限設定 GOMEMLIMIT。Go 會自動配合容器的處理器數量，記憶體不會：
// 沒有設定時，回收前可以用到兩倍，容器就可能因為超過上限被強制結束。
//
// 這是軟性上限，只會讓回收變勤快。工作本身需要更多記憶體時仍會超過。
// 部署者自己設定了 GOMEMLIMIT，或容器沒有上限時，不做任何事。root 是檔案系統的根目錄，測試會換掉。
func limitMemory(log *slog.Logger, root string) {
	if debug.SetMemoryLimit(-1) != math.MaxInt64 {
		return
	}
	limit, ok := containerMemory(root)
	if !ok {
		return
	}
	share := int64(float64(limit) * goMemoryShare)
	debug.SetMemoryLimit(share)
	log.Info("依容器的記憶體上限調整回收時機", "container_mb", limit>>20, "go_mb", share>>20)
}

// containerMemory 讀取 cgroup 的記憶體上限，支援第 1 版與第 2 版。上層也可能有限制，所以取最小的。
func containerMemory(root string) (limit int64, ok bool) {
	groups, err := os.ReadFile(filepath.Join(root, "proc/self/cgroup"))
	if err != nil {
		return 0, false
	}
	limit = math.MaxInt64
	for line := range strings.Lines(string(groups)) {
		// 每一行是「編號:控制器:路徑」，第 2 版的控制器是空的。
		_, rest, _ := strings.Cut(strings.TrimSpace(line), ":")
		controllers, path, _ := strings.Cut(rest, ":")
		base, file := "sys/fs/cgroup", "memory.max"
		switch {
		case controllers == "":
		case strings.Contains(","+controllers+",", ",memory,"):
			base, file = "sys/fs/cgroup/memory", "memory.limit_in_bytes"
		default:
			continue
		}
		for dir := filepath.Clean("/" + path); ; dir = filepath.Dir(dir) {
			// 容器看到的路徑可能是主機上的，找不到就往上一層，最後一定會讀到容器自己的根目錄。
			if b, err := os.ReadFile(filepath.Join(root, base, dir, file)); err == nil {
				if n, err := strconv.ParseInt(strings.TrimSpace(string(b)), 10, 64); err == nil && n > 0 { // "max" 代表沒有上限
					limit = min(limit, n)
				}
			}
			if dir == "/" {
				break
			}
		}
	}
	return limit, limit < 1<<60 // 第 1 版沒有上限時是一個接近最大值的數字
}
