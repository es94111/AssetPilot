// Command assetpilot 是 Go 伺服器的進入點。
//
// 過渡期放在 Next.js 前面接收所有請求：GO_ROUTES 列出的群組由 Go 處理，
// 其餘原樣轉給 LEGACY_URL。
package main

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"net"
	"net/http"
	"net/url"
	"os"
	"os/signal"
	"syscall"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/routes"
	"github.com/es94111/AssetPilot/server/internal/tasks"
)

// maxHeaderBytes 讓網址加上所有標頭的上限等於 Node 的 16 KiB，超過回 431。
// 標準庫會在設定值之外多給 4 KiB。
const maxHeaderBytes = 12 << 10

// shutdownTimeout 是收到停止訊號後，等進行中的請求與背景工作做完的時間。
const shutdownTimeout = 25 * time.Second

func main() {
	log := slog.New(slog.NewJSONHandler(os.Stdout, nil))
	slog.SetDefault(log)
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	if err := run(ctx, config.FromOS(), log, nil); err != nil {
		log.Error("伺服器停止", "err", err)
		os.Exit(1)
	}
}

// run 啟動伺服器，直到 ctx 取消。ready 會收到實際監聽的位址，給測試使用。
func run(ctx context.Context, env config.Env, log *slog.Logger, ready chan<- net.Addr) error {
	target, err := url.Parse(env.Get("LEGACY_URL"))
	if err != nil || (target.Scheme != "http" && target.Scheme != "https") || target.Host == "" {
		return errors.New("LEGACY_URL 要填 Next.js 的內部網址，例如 http://127.0.0.1:3001")
	}
	d := &core.Deps{
		Env: env, Log: log, Now: time.Now,
		HTTP:  &http.Client{Timeout: 30 * time.Second},
		Tasks: tasks.New(log),
	}
	rt := httpapi.NewRouter(env.Get("GO_ROUTES"), httpapi.LegacyProxy(target))
	rt.Log = log
	routes.Register(rt, d)

	port := env.Get("PORT")
	if port == "" {
		port = "3000"
	}
	listener, err := (&net.ListenConfig{}).Listen(ctx, "tcp", net.JoinHostPort(env.Get("HOSTNAME"), port))
	if err != nil {
		return err
	}
	entry := httpapi.Entry(httpapi.EntryOptions{Env: env, Now: d.Now, Log: log, ClientIP: httpapi.ClientIPFunc(env)})
	srv := newServer(entry(rt))
	served := make(chan error, 1)
	go func() { served <- srv.Serve(listener) }()
	log.Info("伺服器已啟動", "addr", listener.Addr().String(), "go_routes", env.Get("GO_ROUTES"), "go_operations", len(rt.Owned()))
	if ready != nil {
		ready <- listener.Addr()
	}

	select {
	case err := <-served:
		return err
	case <-ctx.Done():
	}
	log.Info("停止接受新請求")
	grace, cancel := context.WithTimeout(context.WithoutCancel(ctx), shutdownTimeout)
	defer cancel()
	// 先等請求做完，再等它們留下的背景工作。
	if err := errors.Join(srv.Shutdown(grace), d.Tasks.Close(grace)); err != nil {
		return fmt.Errorf("沒有在期限內停止: %w", err)
	}
	return nil
}

// newServer 沒有設定讀寫本文的期限，大檔下載與較慢的上傳才不會被中斷。
func newServer(h http.Handler) *http.Server {
	return &http.Server{
		Handler: h, ReadHeaderTimeout: 10 * time.Second, IdleTimeout: 120 * time.Second,
		MaxHeaderBytes: maxHeaderBytes, ErrorLog: slog.NewLogLogger(slog.Default().Handler(), slog.LevelWarn),
	}
}
