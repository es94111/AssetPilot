package routes_test

import (
	"runtime"
	"strings"
	"sync/atomic"
	"testing"
	"time"
)

// review47Peak 量測 work 執行期間記憶體最多增加多少。量測的測試不可以同時執行。
func review47Peak(work func()) int64 {
	runtime.GC()
	var start runtime.MemStats
	runtime.ReadMemStats(&start)
	var peak atomic.Uint64
	stop, stopped := make(chan struct{}), make(chan struct{})
	go func() {
		defer close(stopped)
		for {
			var m runtime.MemStats
			runtime.ReadMemStats(&m)
			peak.Store(max(peak.Load(), m.HeapAlloc))
			select {
			case <-stop:
				return
			case <-time.After(2 * time.Millisecond):
			}
		}
	}()
	work()
	close(stop)
	<-stopped
	return int64(peak.Load()) - int64(start.HeapAlloc)
}

// 備份檔解壓縮後最多可以到 1 GiB，而且整份解成物件。幾 KB 的上傳就能占用上百 MB，
// 10 MiB 以內的上傳足以用光伺服器的記憶體。這裡只用很小的份量量測倍數。
func TestReview47BundleMemory(t *testing.T) {
	v := review47New(t)
	const rows = 300_000
	content := []byte("[" + strings.Repeat("{},", rows-1) + "{}]")
	upload := review47Bundle(t, map[string]any{"categories": content})
	v.Token("jia")
	code := 0
	used := review47Peak(func() { code = v.Do("jia", "POST", review47Restore, upload).Code })
	t.Logf("上傳 %d bytes，解壓縮 %d bytes，記憶體最多增加 %d MiB，狀態 %d", len(upload), len(content), used>>20, code)
	if used > 32<<20 {
		t.Errorf("%d bytes 的上傳占用了 %d MiB，是解壓縮後大小的 %d 倍", len(upload), used>>20, used/int64(len(content)))
	}
}

// 不必登入的端點也把最多 10 MiB 的 JSON 整份解成物件。內容全是很小的物件時，
// 占用的記憶體是內容的好幾十倍，同時送出幾十個就能用光記憶體。這裡只送 2 MiB。
func TestReview47PublicBodyMemory(t *testing.T) {
	v := review47New(t)
	body := []byte(`{"ticket":[` + strings.Repeat(`{"":0},`, 2<<20/7) + `0]}`)
	for _, path := range []string{"/api/app/auth-ticket/exchange", "/api/auth/recovery/verify"} {
		code := 0
		used := review47Peak(func() {
			code = v.Do("", "POST", path, body, "Content-Type", "application/json", "Origin", "https://app.example.test").Code
		})
		t.Logf("%s 送出 %d bytes，記憶體最多增加 %d MiB，狀態 %d", path, len(body), used>>20, code)
		if used > 10*int64(len(body)) {
			t.Errorf("%s 沒有登入就能用 %d bytes 占用 %d MiB，是內容的 %d 倍", path, len(body), used>>20, used/int64(len(body)))
		}
	}
}
