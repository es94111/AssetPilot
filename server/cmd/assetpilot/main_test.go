package main

import (
	"context"
	"io"
	"log/slog"
	"net"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/config"
)

func TestRunRequiresLegacyURL(t *testing.T) {
	for _, value := range []string{"", "127.0.0.1:3001", "ftp://127.0.0.1", "http://"} {
		if err := run(t.Context(), config.FromMap(map[string]string{"LEGACY_URL": value}), slog.New(slog.DiscardHandler), nil); err == nil {
			t.Errorf("LEGACY_URL=%q 應拒絕啟動", value)
		}
	}
}

// 收到停止訊號時，進行中的請求要做完，之後不再接受新連線。
func TestShutdownFinishesActiveRequest(t *testing.T) {
	arrived, release := make(chan struct{}), make(chan struct{})
	legacy := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		close(arrived)
		<-release
		_, _ = io.WriteString(w, "done")
	}))
	defer legacy.Close()
	ctx, stop := context.WithCancel(t.Context())
	defer stop()
	ready, stopped := make(chan net.Addr, 1), make(chan error, 1)
	env := config.FromMap(map[string]string{"LEGACY_URL": legacy.URL, "PORT": "0", "HOSTNAME": "127.0.0.1"})
	go func() { stopped <- run(ctx, env, slog.New(slog.DiscardHandler), ready) }()
	base := "http://" + (<-ready).String()

	body := make(chan string, 1)
	go func() {
		res, err := http.Get(base + "/slow")
		if err != nil {
			body <- err.Error()
			return
		}
		defer func() { _ = res.Body.Close() }()
		b, _ := io.ReadAll(res.Body)
		body <- string(b)
	}()
	<-arrived
	stop()
	close(release)
	if got := <-body; got != "done" {
		t.Errorf("進行中的請求被中斷：%s", got)
	}
	if err := <-stopped; err != nil {
		t.Errorf("正常停止不應回報錯誤：%v", err)
	}
	if res, err := http.Get(base + "/new"); err == nil {
		_ = res.Body.Close()
		t.Error("停止後仍接受新連線")
	}
}
