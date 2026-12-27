package main

import (
	"context"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
)

func TestHealthcheck(t *testing.T) {
	status, body := http.StatusOK, `{"status":"ok"}`
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet || r.URL.Path != "/api/health" {
			t.Errorf("收到 %s %s", r.Method, r.URL)
		}
		w.WriteHeader(status)
		_, _ = io.WriteString(w, body)
	}))
	defer server.Close()
	_, port, err := net.SplitHostPort(server.Listener.Addr().String())
	if err != nil {
		t.Fatal(err)
	}
	check := func(host string) error {
		ctx, cancel := context.WithTimeout(t.Context(), 5*time.Second)
		defer cancel()
		// 有設定代理伺服器時也要直接連本機。
		return healthcheck(ctx, config.FromMap(map[string]string{"HOSTNAME": host, "PORT": port, "HTTP_PROXY": "http://127.0.0.1:1"}), nil)
	}
	for _, host := range []string{"", "0.0.0.0", "127.0.0.1"} {
		if err := check(host); err != nil {
			t.Errorf("HOSTNAME=%q：%v", host, err)
		}
	}
	for _, bad := range []struct {
		status int
		body   string
	}{{503, `{"status":"ok"}`}, {200, `{"status":"down"}`}, {200, "<html>"}, {200, ""}} {
		status, body = bad.status, bad.body
		if check("") == nil {
			t.Errorf("回應 %d %q 不該算正常", bad.status, bad.body)
		}
	}
	status, body = http.StatusOK, `{"status":"ok"}`
	t.Setenv("HOSTNAME", "0.0.0.0")
	t.Setenv("PORT", port)
	// 每 30 秒執行一次，不能去碰設定檔與它的鎖。
	settings := filepath.Join(t.TempDir(), "none", ".env")
	t.Setenv("ENV_PATH", settings)
	run := func(args ...string) (int, string) {
		var out, errs strings.Builder
		return runCommand(t.Context(), args, &out, &errs), out.String() + errs.String()
	}
	if code, out := run("healthcheck"); code != 0 || out != "" {
		t.Errorf("指令得到 %d %q", code, out)
	}
	if _, err := os.Stat(filepath.Dir(settings)); !os.IsNotExist(err) {
		t.Errorf("健康檢查建立了設定檔的資料夾：%v", err)
	}
	if code, out := run("healthcheck", "extra"); code != 1 || !strings.Contains(out, "用法") {
		t.Errorf("多餘的參數得到 %d %q", code, out)
	}
	server.Close()
	if code, out := run("healthcheck"); code != 1 || out == "" {
		t.Errorf("沒有回應時得到 %d %q", code, out)
	}
	if check("") == nil {
		t.Error("沒有程式在監聽時不該算正常")
	}
}
