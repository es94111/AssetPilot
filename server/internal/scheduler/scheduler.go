// Package scheduler 管理所有自動工作：固定時間執行的，以及已登入的請求順便做的。
// 對應 instrumentation.ts 與 lib/requestMaintenance.ts。
//
//	scheduler.Attach(d)          // 登記路由之後呼叫一次，掛上已登入的請求順便做的工作
//	scheduler.New(d, o).Run(ctx) // 啟動檢查通過後才開始，ctx 取消就停止
//
// 每項工作只有 ASSETPILOT_GO_JOBS 列出時才由 Go 執行，其餘留給 Node。唯一的例外是金鑰輪替的心跳，
// 那不是輪替本身，而是每個執行個體都要回報自己讀不讀得到新金鑰，見 keyrotation 的套件註解。
//
// 固定收支與 Webhook 由請求觸發的部分，由 recurring 和 webhooks 自己掛上，這裡不重複。
package scheduler

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"runtime/debug"
	"sync"
	"time"

	"github.com/es94111/AssetPilot/server/internal/appleauth"
	"github.com/es94111/AssetPilot/server/internal/backup"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/invoices"
	"github.com/es94111/AssetPilot/server/internal/keyrotation"
	"github.com/es94111/AssetPilot/server/internal/ledger"
	"github.com/es94111/AssetPilot/server/internal/mailer"
	"github.com/es94111/AssetPilot/server/internal/push"
	"github.com/es94111/AssetPilot/server/internal/statsreport"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/webhooks"
)

const resticInterval = 30 * time.Second // 對應 tickInterval

// job 是一項固定時間執行的工作。
type job struct {
	name    string
	every   time.Duration
	atStart bool            // 啟動時先做一次，否則等第一個間隔
	limit   time.Duration   // 一輪最久多久，到期就取消，0 代表不限
	wake    <-chan struct{} // 收到通知就提早做
	run     func(context.Context) error
}

// Options 只有雙站比對的測試版會用到。
type Options struct {
	// NoHeartbeat 不回報金鑰輪替的心跳。比對的左站是單獨的 Node，多出一個執行個體就對不上。
	NoHeartbeat bool
}

// Scheduler 執行固定時間的工作。每項各自進行，一項卡住或失敗不影響其他項。
type Scheduler struct {
	log   *slog.Logger
	ready func() error
	jobs  []job
}

// New 依設定決定要執行哪些工作，還不會開始。
func New(d *core.Deps, o Options) *Scheduler {
	s := &Scheduler{log: d.Log}
	if d.Access != nil {
		s.ready = d.Access.Ready
	}
	rotation := keyrotation.From(d)
	if !o.NoHeartbeat {
		s.jobs = append(s.jobs, job{
			name: "keyring-heartbeat", every: keyrotation.HeartbeatInterval, atStart: true, limit: time.Minute, run: rotation.Heartbeat,
		})
	}
	s.jobs = append(s.jobs, job{name: "apple-grant-revocation", every: time.Minute, atStart: true, limit: time.Minute, run: appleauth.From(d).RetryRevocations})
	if d.Ledger != nil {
		s.jobs = append(s.jobs, job{name: "ledger-invitation-cleanup", every: ledger.ReminderInterval, atStart: true, limit: time.Minute, run: d.Ledger.ForgetDeletedInvitations})
	}
	if mail := mailer.From(d); d.Ledger != nil && mail.ActiveProviders().Any() {
		s.jobs = append(s.jobs, job{
			name: "ledger-invitation-reminder", every: ledger.ReminderInterval, atStart: true, limit: 10 * time.Minute,
			run: func(ctx context.Context) error { return d.Ledger.RemindInvitees(ctx, mail.SendLetter) },
		})
	}
	add := func(name string, j job) {
		if config.GoRuns(d.Env, name) {
			j.name = name
			s.jobs = append(s.jobs, j)
		}
	}
	add(config.JobInvoiceMatch, job{every: invoices.MatchInterval, limit: 5 * time.Minute, run: func(ctx context.Context) error {
		invoices.From(d).RetryMatches(ctx)
		return nil
	}})
	// 新的事件會馬上送，這裡負責到期的重試。Node 要等有人開頁面才會重試。
	add(config.JobWebhook, job{every: time.Minute, limit: time.Hour, run: webhooks.From(d).DeliverNow})
	add(config.JobPush, job{every: push.Interval, atStart: true, limit: time.Hour, run: func(ctx context.Context) error {
		_, err := push.From(d).RunAll(ctx)
		return err
	}})
	// Node 要等本人打開網站才會寄，那天沒打開就收不到。
	add(config.JobReports, job{every: statsreport.Interval, atStart: true, limit: time.Hour, run: statsreport.From(d).RunAll})
	if backups := backup.From(d); backups.ResticConfigured() {
		// 備份的時間由 backup 自己限制，大型備份庫的第一次備份可能要好幾個小時。
		add(config.JobRestic, job{every: resticInterval, atStart: true, wake: backups.ResticWake(), run: backups.ResticTick})
	}
	// 到期就停在兩批之間，狀態仍是執行中，下一輪接著做。
	add(config.JobKeyring, job{every: keyrotation.TickInterval, atStart: true, limit: time.Hour, run: rotation.Tick})
	return s
}

// Run 執行到 ctx 取消，並等進行中的工作停下來才返回。
//
// ctx 要在一收到停止訊號就取消。每項工作都能中斷後接續，不必等它做完。
func (s *Scheduler) Run(ctx context.Context) {
	var running sync.WaitGroup
	for _, j := range s.jobs {
		running.Go(func() { s.loop(ctx, j) })
	}
	running.Wait()
}

func (s *Scheduler) loop(ctx context.Context, j job) {
	tick := time.NewTicker(j.every)
	defer tick.Stop()
	if j.atStart {
		s.once(ctx, j)
	}
	for {
		select { // 上一輪超過間隔時，錯過的那一次就跳過，不會緊接著補做
		case <-tick.C:
		default:
		}
		select {
		case <-ctx.Done():
			return
		case <-tick.C:
		case <-j.wake:
		}
		if ctx.Err() == nil {
			s.once(ctx, j)
		}
	}
}

// once 做一輪。錯誤與 panic 只寫進紀錄，下一輪照常執行。
func (s *Scheduler) once(ctx context.Context, j job) {
	if s.ready != nil && s.ready() != nil {
		return // 正在還原資料庫，資料表隨時會被換掉
	}
	defer func() {
		if p := recover(); p != nil {
			s.log.Error("自動工作異常中止", "job", j.name, "panic", fmt.Sprint(p), "stack", string(debug.Stack()))
		}
	}()
	limited := ctx
	if j.limit > 0 {
		var cancel context.CancelFunc
		limited, cancel = context.WithTimeout(ctx, j.limit)
		defer cancel()
	}
	err := j.run(limited)
	switch {
	case ctx.Err() != nil: // 停止中，被中斷不算失敗
	case errors.Is(limited.Err(), context.DeadlineExceeded):
		s.log.Error("自動工作超過時間上限，已取消", "job", j.name, "limit", j.limit, "err", err)
	case store.IsUnavailable(err):
		s.log.Warn("資料庫連不上，這一輪自動工作沒有做", "job", j.name, "err", err)
	case err != nil:
		s.log.Error("自動工作失敗", "job", j.name, "err", err)
	}
}
