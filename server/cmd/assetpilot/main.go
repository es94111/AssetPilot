// Command assetpilot 是 Go 伺服器的進入點。
//
// 過渡期放在 Next.js 前面接收所有請求：GO_ROUTES 列出的群組由 Go 處理，其餘原樣轉給 LEGACY_URL。
// 沒有設定 LEGACY_URL 代表已經沒有 Node，全部的 API、自動工作、資料表與網頁都由 Go 負責。
//
// 後面加上參數時執行一次性的維護指令，見 commands.go。
package main

import (
	"context"
	"crypto/tls"
	"errors"
	"fmt"
	"log/slog"
	"net"
	"net/http"
	"net/url"
	"os"
	"os/signal"
	"strings"
	"syscall"
	"time"

	"github.com/getsentry/sentry-go"

	"github.com/es94111/AssetPilot/server/internal/app"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/obs"
	"github.com/es94111/AssetPilot/server/internal/web"
)

// maxHeaderBytes 讓網址加上所有標頭的上限等於 Node 的 16 KiB，超過回 431。
// 標準庫會在設定值之外多給 4 KiB。
const maxHeaderBytes = 12 << 10

// 停止的期限。兩段再加上最後送出錯誤回報的 1 秒，要少於 Docker 的 30 秒。測試會改短。
var (
	shutdownTimeout = 25 * time.Second // 收到停止訊號後，等進行中的請求與背景工作做完的時間
	abortTimeout    = 2 * time.Second  // 取消沒做完的請求後，最後收尾的時間
)

func main() {
	if len(os.Args) > 1 {
		os.Exit(runCommand(context.Background(), os.Args[1:], os.Stdout, os.Stderr))
	}
	if err := start(); err != nil {
		os.Exit(1)
	}
}

func start() error {
	log := obs.NewLogger(config.FromOS(), os.Stdout)
	// 過渡期的金鑰由 Node 產生，Go 只等它寫好。
	env, err := config.LoadWith(log, config.Options{GenerateSecrets: !config.NodeBehind(config.FromOS())})
	if err != nil {
		log.Error("讀不到設定", "err", err)
		return err
	}
	log = obs.NewLogger(env, os.Stdout) // LOG_LEVEL 可能寫在 ENV_PATH 檔案裡
	slog.SetDefault(log)
	limitMemory(log, "/")
	if obs.InitSentry(env, log) {
		defer sentry.Flush(time.Second)
	}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	if err := run(ctx, env, log, nil); err != nil {
		log.Error("伺服器停止", "err", err)
		return err
	}
	return nil
}

// run 啟動伺服器，直到 ctx 取消或啟動檢查失敗。ready 會收到實際監聽的位址，給測試使用。
func run(ctx context.Context, env config.Env, log *slog.Logger, ready chan<- net.Addr) error {
	env, legacy, site, err := behind(env)
	if err != nil {
		return err
	}
	o := app.Options{Env: env, Log: log, Now: time.Now, HTTP: newClient(env, log), Legacy: legacy, Web: site}
	if _, err := os.Stat("changelog.json"); site != nil && err != nil {
		log.Warn("工作目錄下沒有 changelog.json，版本會顯示成 0.0", "err", err)
	}
	if err := instrument(&o); err != nil {
		return err
	}
	a, err := app.New(ctx, o)
	if err != nil {
		return err
	}
	port := env.Get("PORT")
	if port == "" {
		port = "3000"
	}
	listener, err := (&net.ListenConfig{}).Listen(ctx, "tcp", net.JoinHostPort(env.Get("HOSTNAME"), port))
	if err != nil {
		return errors.Join(err, a.Close(ctx))
	}
	srv := newServer(a.Handler)
	served, checked := make(chan error, 1), make(chan error, 1)
	go func() { served <- srv.Serve(listener) }()
	go func() { checked <- a.Check(ctx) }()
	log.Info("伺服器已啟動", "addr", listener.Addr().String(), "go_routes", env.Get("GO_ROUTES"), "go_operations", len(a.Router.Owned()))
	if ready != nil {
		ready <- listener.Addr()
	}

	var failed error
	for running := true; running; {
		select {
		case failed = <-served:
			running = false
		case err := <-checked:
			if err != nil && ctx.Err() == nil {
				failed, running = fmt.Errorf("啟動檢查沒有通過: %w", err), false
			}
			if err == nil {
				a.AnnounceSetup(ctx, os.Stderr)
				a.StartJobs(ctx) // 收到停止訊號時立刻取消，不等請求做完
			}
			checked = nil
		case <-ctx.Done():
			running = false
		}
	}
	log.Info("停止接受新請求")
	grace, cancel := context.WithTimeout(context.WithoutCancel(ctx), shutdownTimeout)
	defer cancel()
	// 先等請求做完，再等它們留下的背景工作，最後關閉資料庫。
	err = srv.Shutdown(grace)
	if err != nil {
		_ = srv.Close() // 取消還沒做完的請求，它們占用的資料庫連線才會歸還
		grace, cancel = context.WithTimeout(context.WithoutCancel(ctx), abortTimeout)
		defer cancel()
	}
	return errors.Join(failed, err, a.Close(grace))
}

// behind 決定不屬於 API 的請求由誰回應：後面的 Next.js，或是匯出的靜態網頁。
//
// 網頁資料夾由 WEB_DIR 指定，預設是工作目錄下的 web，和 changelog.json 放在一起。
func behind(env config.Env) (config.Env, http.Handler, *web.Files, error) {
	if !config.NodeBehind(env) {
		dir := env.Get("WEB_DIR")
		if dir == "" {
			dir = "web"
		}
		files, err := web.Open(dir)
		return alone(env), nil, files, err
	}
	target, err := url.Parse(env.Get("LEGACY_URL"))
	if err != nil || (target.Scheme != "http" && target.Scheme != "https") || target.Host == "" {
		return env, nil, nil, errors.New("LEGACY_URL 要填 Next.js 的內部網址，例如 http://127.0.0.1:3001")
	}
	return env, httpapi.LegacyProxy(target), nil, nil
}

// alone 讓後面沒有 Node 的伺服器負責全部的 API 與自動工作。
func alone(env config.Env) config.Env {
	return env.With(map[string]string{"GO_ROUTES": "all", "ASSETPILOT_GO_JOBS": strings.Join(config.Jobs(), ",")})
}

// newServer 沒有設定讀寫本文的期限，大檔下載與較慢的上傳才不會被中斷。
func newServer(h http.Handler) *http.Server {
	return &http.Server{
		Handler: h, ReadHeaderTimeout: 10 * time.Second, IdleTimeout: 120 * time.Second,
		MaxHeaderBytes: maxHeaderBytes, ErrorLog: slog.NewLogLogger(slog.Default().Handler(), slog.LevelWarn),
	}
}

// newClient 是所有對外連線共用的用戶端，另外信任 NODE_EXTRA_CA_CERTS 的憑證。
func newClient(env config.Env, log *slog.Logger) *http.Client {
	roots, err := config.ExtraCAs(env)
	if err != nil {
		log.Warn("讀不到額外的憑證，只信任系統憑證", "err", err)
	}
	return &http.Client{Timeout: 30 * time.Second, Transport: &http.Transport{
		// 沒有設定 Proxy：Node 的 fetch 也不使用 HTTP_PROXY。
		TLSClientConfig:     &tls.Config{RootCAs: roots, MinVersion: tls.VersionTLS12},
		ForceAttemptHTTP2:   true,
		MaxIdleConns:        100,
		IdleConnTimeout:     90 * time.Second,
		TLSHandshakeTimeout: 10 * time.Second,
	}}
}
