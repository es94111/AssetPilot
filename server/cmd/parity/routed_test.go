package main

import (
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/station"
)

func TestTally(t *testing.T) {
	got := count([]string{station.Forwarded, "tags GET /api/tags", "tags GET /api/tags", "public GET /api/health", ""})
	if got.Go["tags GET /api/tags"] != 2 || got.String() != "Go 處理 3 個請求、轉送 1 個、入口檢查直接回應 1 個" {
		t.Errorf("%v", got)
	}
	if text := count([]string{station.Forwarded}).String(); text != "Go 處理 0 個請求、轉送 1 個" {
		t.Error(text)
	}
}

// --go 模式有差異時仍要列出原因、統計與憑證對照，才能繼續比對資料庫。
func TestGoModeReportsDifferencesAfterSendingEverything(t *testing.T) {
	server := func(body, route string) int {
		s := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
			w.Header().Set("Content-Type", "application/json")
			if route != "" {
				w.Header().Set(station.RouteHeader, route)
			}
			_, _ = w.Write([]byte(body))
		}))
		t.Cleanup(s.Close)
		return s.Listener.Addr().(*net.TCPAddr).Port
	}
	input := func(goRoutes string) string {
		return fmt.Sprintf(`{"goRoutes":%q,"left":%d,"right":%d,"cases":[{"name":"getItem/success","method":"GET","path":"/api/items/1","expectStatus":200}]}`,
			goRoutes, server(`{"count":1}`, ""), server(`{"count":2}`, "items GET /api/items/{id}"))
	}
	logs := map[uintptr]*strings.Builder{4: {}, 5: {}}
	real := openLog
	openLog = func(fd uintptr) io.Writer { return logs[fd] }
	defer func() { openLog = real }()
	err := run(strings.NewReader(input("items")), []byte(testSpec))
	if !errors.Is(err, errDifferent) || !strings.Contains(err.Error(),
		"[getItem/success] GET /api/items/1（Go 的 items 群組處理） 欄位 /count：Node=數字（整數） Go=數字（整數），但值不同") {
		t.Fatalf("--go 模式的差異：%v", err)
	}
	if logs[4].String() != "#0\n" || logs[5].String() != "#0\n" {
		t.Errorf("請求標記 %q %q", logs[4], logs[5])
	}
	if err := run(strings.NewReader(input("")), []byte(testSpec)); err == nil || errors.Is(err, errDifferent) ||
		!strings.Contains(err.Error(), "欄位 /count：A 站（Node）=數字（整數） B 站（Node）=數字（整數），但值不同") {
		t.Fatalf("沒有 --go 時有差異要照舊停止：%v", err)
	}
}
