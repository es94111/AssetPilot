// Package app 依設定組裝伺服器：資料庫、金鑰環、登入、帳本與路由。
// 主程式、整合測試與雙站比對使用同一套組裝。
package app

import (
	"context"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"sync"
	"sync/atomic"
	"time"

	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/ledger"
	"github.com/es94111/AssetPilot/server/internal/login"
	"github.com/es94111/AssetPilot/server/internal/routes"
	"github.com/es94111/AssetPilot/server/internal/scheduler"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/tasks"
	"github.com/es94111/AssetPilot/server/internal/web"
)

type Options struct {
	Env  config.Env
	Log  *slog.Logger
	Now  func() time.Time
	HTTP *http.Client
	// Legacy 處理還沒搬到 Go 的路徑。過渡期是轉送給 Next.js。
	Legacy http.Handler
	// Web 是匯出的靜態網頁。沒有 Node 時由它取代 Legacy。
	Web *web.Files
	// Jobs 只有雙站比對的測試版才需要設定。
	Jobs scheduler.Options
}

type App struct {
	Deps   *core.Deps
	Router *httpapi.Router
	// Handler 是完整的請求路徑：入口檢查在外，路由在內。
	Handler http.Handler

	keys    *keyring.DB
	checked atomic.Bool
	retry   time.Duration
	life    context.Context // New 收到的 ctx，程式停止時取消

	pausing sync.Mutex // 保護 paused，並讓「檢查編號」和「開放」一起完成
	paused  bool
	round   atomic.Int64 // 第幾次暫停

	jobs     *scheduler.Scheduler
	stopJobs context.CancelFunc
	running  sync.WaitGroup // 固定時間執行的工作
}

// New 建立所有元件並登記路由。設定錯誤會回傳錯誤，資料庫暫時離線不會。
// 接著要呼叫 Check，通過以前需要登入的 API 一律回 503。
func New(ctx context.Context, o Options) (*App, error) {
	st, err := store.Connect(ctx, o.Env, o.Log)
	if err != nil {
		return nil, err
	}
	a := &App{retry: time.Second, life: ctx}
	a.keys = keyring.NewDB(keyring.Options{Store: st, Env: o.Env, Now: o.Now, HTTP: o.HTTP, Log: o.Log})
	background := tasks.New(o.Log)
	clientIP := httpapi.ClientIPFunc(o.Env)
	guard := &access.Guard{Ready: a.ready}
	login := auth.New(auth.Options{
		Store: st, Env: o.Env, Keys: a.keys, Now: o.Now, Log: o.Log, HTTP: o.HTTP, Tasks: background, ClientIP: clientIP,
	})
	ledgers := ledger.New(ledger.Options{Store: st, Env: o.Env, Now: o.Now, Log: o.Log, Tasks: background, Hooks: &guard.Hooks})
	guard.Auth, guard.Ledgers = login, ledgers
	a.Deps = &core.Deps{
		Env: o.Env, Store: st, Log: o.Log, Now: o.Now, HTTP: o.HTTP, Keys: a.keys, Tasks: background,
		Access: guard, Auth: login, Ledger: ledgers,
		Audit:    audit.New(audit.Options{Store: st, Env: o.Env, Now: o.Now, Log: o.Log}),
		ClientIP: clientIP, Pause: a.pause,
	}
	pages := o.Legacy
	if o.Web != nil {
		pages = web.New(o.Web, a.Deps)
	}
	a.Router = httpapi.NewRouter(o.Env.Get("GO_ROUTES"), pages)
	a.Router.Log, a.Router.Final = o.Log, !config.NodeBehind(o.Env)
	routes.Register(a.Router, a.Deps)
	scheduler.Attach(a.Deps) // 要在登記路由之後，見 Attach
	if jobs := config.Unattended(o.Env); len(jobs) > 0 {
		o.Log.Warn("這些自動工作兩邊都不會執行，請一起檢查 GO_ROUTES 與 ASSETPILOT_GO_JOBS", "jobs", jobs)
	}
	a.jobs, a.stopJobs = scheduler.New(a.Deps, o.Jobs), func() {}
	a.Handler = httpapi.Entry(httpapi.EntryOptions{Env: o.Env, Now: o.Now, Log: o.Log, ClientIP: clientIP})(a.Router)
	return a, nil
}

func (a *App) ready() error {
	if a.checked.Load() {
		return nil
	}
	return store.ErrUnavailable
}

// verify 檢查一次資料庫結構並開啟金鑰環，通過就開放需要登入的 API。
//
// 檢查期間若又暫停了，結果是舊的資料庫，不能用來開放。
func (a *App) verify(ctx context.Context) error {
	round := a.round.Load()
	extra, err := a.Deps.Store.VerifySchema(ctx)
	if err == nil {
		_, err = a.keys.Initialize(ctx)
	}
	if err != nil {
		return err
	}
	if !a.open(round) {
		return nil
	}
	if len(extra) > 0 {
		a.Deps.Log.Warn("資料庫有程式不認得的限制或觸發器，可能影響寫入結果", "names", extra)
	}
	return nil
}

// open 只在暫停的編號沒有變時開放，回傳是否開放了。
func (a *App) open(round int64) bool {
	a.pausing.Lock()
	defer a.pausing.Unlock()
	if a.paused || a.round.Load() != round {
		return false
	}
	a.checked.Store(true)
	return true
}

// pause 對應 core.Deps.Pause。每次暫停都有新的編號，之前留下的 resume 與背景重試看到編號變了就不做事。
//
// 還原前會先確認結構與金鑰環，所以結束後檢查不過通常是資料庫剛好連不上。這時維持 503 並在背景重試，不會停止伺服器。
func (a *App) pause() (resume func(context.Context)) {
	a.pausing.Lock()
	defer a.pausing.Unlock()
	round := a.round.Add(1)
	a.paused = true
	a.checked.Store(false)
	return func(ctx context.Context) {
		a.pausing.Lock()
		current := a.round.Load() == round
		if current {
			a.paused = false
		}
		a.pausing.Unlock()
		if !current {
			return
		}
		a.keys.ClearCache()
		err := a.verify(ctx)
		if err == nil {
			return
		}
		a.Deps.Log.Error("更換資料庫後的檢查沒有通過，需要登入的功能暫停使用，會繼續重試", "err", err)
		go func() {
			for {
				select {
				case <-a.life.Done():
					return
				case <-time.After(a.retry):
				}
				if a.round.Load() != round {
					return // 又暫停了，由新的那一次負責
				}
				if a.verify(a.life) == nil {
					a.Deps.Log.Info("更換資料庫後的檢查通過")
					return
				}
			}
		}()
	}
}

// Check 檢查資料庫結構並開啟金鑰環，通過才回傳 nil。回傳錯誤時必須停止伺服器。
//
// 資料庫離線時會重試。過渡期由 Node 建立與升級資料表，Go 可能比它早啟動，
// 所以結構還不完整時也重試，不直接停止。沒有 Node 時由 Go 建立，結構不符就停止，不會自己修改。
func (a *App) Check(ctx context.Context) error {
	standalone, migrated := !config.NodeBehind(a.Deps.Env), false
	for logged := ""; ; {
		var err error
		if standalone && !migrated {
			err = a.Deps.Store.Migrate(ctx, a.Deps.Env)
			migrated = err == nil
		}
		if err == nil {
			err = a.verify(ctx)
		}
		var schema *store.SchemaError
		switch {
		case err == nil:
			a.Deps.Log.Info("啟動檢查通過")
			return nil
		case ctx.Err() != nil:
			return ctx.Err()
		case standalone && errors.As(err, &schema):
			return fmt.Errorf("%w。請先換回 v6 的最後一版啟動一次，讓它把資料庫升級完，再使用這個版本", err)
		case !store.IsUnavailable(err) && !errors.As(err, &schema):
			return err
		}
		if logged != err.Error() { // 同樣的原因只記一次
			logged = err.Error()
			a.Deps.Log.Warn("啟動檢查還沒通過，會繼續重試", "err", err)
		}
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-time.After(a.retry):
		}
	}
}

// AnnounceSetup 在還沒有管理員時建立首次設定的一次性憑證，印到 w。Check 通過後呼叫一次。
// 後面還有 Node 時不做事，由 Node 建立並印出。
func (a *App) AnnounceSetup(ctx context.Context, w io.Writer) {
	if config.NodeBehind(a.Deps.Env) {
		return
	}
	token, err := login.From(a.Deps).EnsureSetupBootstrapToken(ctx)
	if err == nil && token != nil {
		err = token.Print(w)
	}
	if err != nil {
		a.Deps.Log.Error("無法建立首次設定憑證", "err", err)
	}
}

// StartJobs 開始固定時間執行的工作，在 Check 通過後呼叫一次。
//
// ctx 要在一收到停止訊號就取消，備份等工作才有時間收尾。Close 會等它們停下來。
func (a *App) StartJobs(ctx context.Context) {
	ctx, a.stopJobs = context.WithCancel(ctx)
	a.running.Go(func() { a.jobs.Run(ctx) })
}

// Close 等背景工作做完再關閉資料庫。要在 HTTP 伺服器停止之後呼叫。
// 期限到了就回傳錯誤，不再等還占著連線的查詢。
func (a *App) Close(ctx context.Context) error {
	a.stopJobs()
	stopped := make(chan struct{})
	go func() { a.running.Wait(); close(stopped) }()
	var stuck error
	select {
	case <-stopped:
	case <-ctx.Done():
		stuck = errors.New("自動工作沒有在期限內停止")
	}
	err := errors.Join(stuck, a.Deps.Tasks.Close(ctx))
	closed := make(chan struct{})
	go func() { a.Deps.Store.Pool.Close(); close(closed) }()
	select {
	case <-closed:
		return err
	case <-ctx.Done():
		return errors.Join(err, errors.New("還有資料庫連線沒有歸還"))
	}
}
