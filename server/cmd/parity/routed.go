package main

import (
	"fmt"
	"io"
	"os"
	"strconv"

	"github.com/es94111/AssetPilot/server/internal/station"
)

// tally 統計右站的請求由誰處理，避免以為測了 Go，其實全部轉送。
type tally struct {
	Go        map[string]int `json:"go"` // 「群組 方法 路徑」→ 請求數
	Forwarded int            `json:"forwarded"`
	// Entry 是在進入路由前就由 Go 的入口檢查回應的請求，例如限流或沒有登入。
	Entry int `json:"entry"`
}

func count(served []string) tally {
	t := tally{Go: map[string]int{}}
	for _, route := range served {
		switch route {
		case station.Forwarded:
			t.Forwarded++
		case "":
			t.Entry++
		default:
			t.Go[route]++
		}
	}
	return t
}

func (t tally) String() string {
	handled := 0
	for _, n := range t.Go {
		handled += n
	}
	text := fmt.Sprintf("Go 處理 %d 個請求、轉送 %d 個", handled, t.Forwarded)
	if t.Entry > 0 {
		text += fmt.Sprintf("、入口檢查直接回應 %d 個", t.Entry)
	}
	return text
}

// openLog 開啟 twins.mjs 傳進來的識別碼紀錄檔，測試時換成記憶體。
var openLog = func(fd uintptr) io.Writer { return os.NewFile(fd, "parity-ids") }

// marker 在識別碼紀錄檔寫入目前是第幾個請求。檔案由 twins.mjs 以附加模式開啟，
// 和測試站共用，寫入順序就是實際發生的順序。
func marker(fd uintptr) func(int) error {
	log := openLog(fd)
	return func(i int) error {
		_, err := io.WriteString(log, "#"+strconv.Itoa(i)+"\n")
		return err
	}
}
