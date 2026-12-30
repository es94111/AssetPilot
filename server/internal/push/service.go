// Package push 管理瀏覽器與手機 App 的推播：訂閱、通知種類開關、事件偵測與發送。
// 瀏覽器的部分對應 lib/webPush*.ts，手機的部分在 native.go、fcm.go 與 apns.go。
//
// 其他套件的用法：
//
//	push.From(d).RunAll(ctx)              // 啟動時與每隔 push.Interval 執行一次，掃描所有訂閱者
//	push.From(d).RunDue(userID, timezone) // 已登入的請求順便檢查這位使用者
//
// 兩者都會自己確認 ASSETPILOT_GO_JOBS 有沒有把 push 交給 Go，沒有就直接略過。
package push

import (
	"context"
	"errors"
	"net/http"
	"net/netip"
	"sync"
	"sync/atomic"
	"time"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/webhooks"
)

// Interval 是背景掃描的間隔，對應 PUSH_SCHEDULE_SCAN_INTERVAL_MS。
const Interval = 5 * time.Minute

// Lease 是掃描租約的有效時間，對應 PUSH_SCHEDULE_LEASE_MS。
const Lease = 15 * time.Minute

const (
	heartbeat = 15 * time.Second // 掃描期間多久延長一次租約
	pageSize  = 100              // 一次讀取的使用者人數
)

// Service 整個程式共用一份，用 From 取得。
type Service struct {
	d         *core.Deps
	keys      keyring
	resolve   resolver
	connect   connector
	cooldown  *httpapi.Cooldown // 只減少重複查詢，不重複發送靠 web_push_send_log
	heartbeat time.Duration
	fcm       *fcm  // Android，沒有設定憑證時是 nil
	apns      *apns // iPhone，沒有設定憑證時是 nil
	waits     waits
	keyIssue  atomic.Value // 上次寫進紀錄的金鑰問題（string），同一個問題只寫一次
}

func From(d *core.Deps) *Service { return core.Shared(d, New) }

func New(d *core.Deps) *Service {
	s := &Service{
		d: d, cooldown: httpapi.NewCooldown(time.Minute, 10_000), heartbeat: heartbeat,
		resolve: webhooks.ResolveTargetAddresses,
		connect: func(addr netip.Addr) http.RoundTripper { return webhooks.PinnedTransport(d, addr) },
	}
	// 設定寫錯時只停用那一個平台，伺服器照常啟動。
	var err error
	if s.fcm, err = newFCM(d.Env, d.HTTP, d.Now); err != nil {
		d.Log.Error("Android 通知沒有啟用", "err", err)
	}
	if s.apns, err = newAPNs(d.Env, d.HTTP, d.Now); err != nil {
		d.Log.Error("iPhone 通知沒有啟用", "err", err)
	}
	return s
}

// RunAll 對應 runDuePushEventsForAllUsers：掃描一次所有訂閱者並發送到期的通知，回傳掃描的人數。
//
// 自己取得、延長並釋放租約，呼叫端不必再上鎖。別的執行個體（包括 Node）正在掃描，
// 或這項工作不由 Go 執行時，回傳 0。瀏覽器的金鑰和資料庫登記的不同時只送到手機，沒有設定手機推播就回傳 0。
// ctx 取消後不再開始新的通知，已經開始的會送完。
func (s *Service) RunAll(ctx context.Context) (scanned int, err error) {
	if !config.GoRuns(s.d.Env, config.JobPush) {
		return 0, nil
	}
	// 每次都清理，不用等租約：停用手機推播之後，留下的識別碼也要刪除。
	if _, err := dbq.New(s.d.Store.Pool).PushDeviceClean(ctx, s.staleBefore()); err != nil {
		return 0, err
	}
	// 沒有管道的執行個體搶到租約也送不出去，所以先檢查。
	to, ok, err := s.channels(ctx)
	if err != nil || !ok {
		return 0, err
	}
	owner, now := ids.New(), s.d.Now()
	if ok, err := s.AcquireLease(ctx, owner); err != nil || !ok {
		return 0, err
	}
	defer func() {
		ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), writeTimeout)
		defer cancel()
		err = errors.Join(err, s.ReleaseLease(ctx, owner))
	}()
	lost, stop := s.keepLease(ctx, owner)
	defer stop()
	stopped := func() bool { return lost.Load() || ctx.Err() != nil }

	q, after := dbq.New(s.d.Store.Pool), ""
	for !stopped() {
		users, err := q.PushSubscribers(ctx, dbq.PushSubscribersParams{After: after, PageSize: pageSize})
		if err != nil {
			return scanned, err
		}
		for _, user := range users {
			if stopped() {
				return scanned, nil
			}
			after = user.ID
			timezone := ""
			if user.Timezone != nil {
				timezone = *user.Timezone
			}
			if err := s.runUser(ctx, to, user.ID, timezone, now, stopped); err != nil {
				s.d.Log.Error("推播掃描失敗", "user_id", user.ID, "err", err)
				continue
			}
			scanned++
		}
		if len(users) < pageSize {
			break
		}
	}
	return scanned, nil
}

// keepLease 在掃描期間延長租約。失去租約時 lost 變成 true，掃描要停下來。
func (s *Service) keepLease(ctx context.Context, owner string) (lost *atomic.Bool, stop func()) {
	lost = &atomic.Bool{}
	ctx, cancel := context.WithCancel(ctx)
	var done sync.WaitGroup
	done.Go(func() {
		tick := time.NewTicker(s.heartbeat)
		defer tick.Stop()
		for {
			select {
			case <-ctx.Done():
				return
			case <-tick.C:
			}
			ok, err := s.RenewLease(ctx, owner)
			if ctx.Err() != nil {
				return
			}
			if err != nil {
				s.d.Log.Error("無法延長推播掃描的租約", "err", err)
			}
			if err != nil || !ok {
				lost.Store(true)
				return
			}
		}
	})
	return lost, func() { cancel(); done.Wait() }
}

// RunDue 對應 dispatchDuePushEvents：檢查一位使用者到期的通知。
//
// userID 是實際登入的人，timezone 是他的時區。每人至少隔 60 秒才檢查一次。
// 工作交給 d.Tasks，不會拖慢目前的請求，失敗只寫紀錄。
func (s *Service) RunDue(userID, timezone string) {
	if !config.GoRuns(s.d.Env, config.JobPush) {
		return
	}
	now := s.d.Now()
	s.d.Tasks.Go("push", func(ctx context.Context) error {
		to, ok, err := s.channels(ctx)
		if err != nil || !ok {
			return err
		}
		return s.runUser(ctx, to, userID, timezone, now, func() bool { return ctx.Err() != nil })
	})
}

// Invited 在邀請建立之後呼叫。收件人已經有帳號、也打開了通知時馬上告訴他，沒有送成的由每五分鐘的掃描接著送。
//
// 在背景執行，邀請的人看到的回應與花費的時間，不會透露這個信箱有沒有帳號。
func (s *Service) Invited(email string) {
	s.now(func(ctx context.Context, to browser, now time.Time) error {
		q := dbq.New(s.d.Store.Pool)
		users, err := q.PushInvitees(ctx, auth.Mailbox(email)) // 舊資料可能有大小寫不同的兩個帳號
		for _, userID := range users {
			events, failed := invitations(ctx, q, userID, now)
			err = errors.Join(err, failed, s.sendAll(ctx, to, userID, events, now, func() bool { return ctx.Err() != nil }))
		}
		return err
	})
}

// Joined 告訴帳本的擁有者有人用這份邀請加入了。回傳 false 代表沒有裝置收到，要改用寄信。
// 他自己關掉這種通知時回傳 true，不能再用信寄給他。站台有沒有推播都一樣，所以先看開關。
func (s *Service) Joined(ctx context.Context, ownerID, invitationID string) (bool, error) {
	allowed, err := preferences(ctx, dbq.New(s.d.Store.Pool), ownerID)
	if err != nil {
		return false, err
	}
	if !allowed.allows(ledgerNews) {
		return true, nil
	}
	if !config.GoRuns(s.d.Env, config.JobPush) {
		return false, nil
	}
	to, ok, err := s.channels(ctx)
	if err != nil || !ok {
		return false, err
	}
	out, err := s.dispatch(ctx, to.keys, ownerID, joinedEvent(invitationID))
	return out.delivered > 0 || out.status == statusDisabled, err // 剛剛才關掉
}

// now 在背景馬上發送，不等下一次掃描。
func (s *Service) now(send func(ctx context.Context, to browser, now time.Time) error) {
	if !config.GoRuns(s.d.Env, config.JobPush) {
		return
	}
	now := s.d.Now()
	s.d.Tasks.Go("push", func(ctx context.Context) error {
		to, ok, err := s.channels(ctx)
		if err != nil || !ok {
			return err
		}
		return send(ctx, to, now)
	})
}

// runUser 掃描並發送一位使用者的通知。一則失敗不影響其他則。
func (s *Service) runUser(ctx context.Context, to browser, userID, timezone string, now time.Time, stopped func() bool) error {
	if !s.cooldown.TryAcquire(userID, now) {
		return nil
	}
	events, err := scan(ctx, s.d.Store.Pool, userID, timezone, now)
	if err != nil {
		return err
	}
	return s.sendAll(ctx, to, userID, events, now, stopped)
}

// sendAll 把 events 逐一送給一位使用者。
func (s *Service) sendAll(ctx context.Context, to browser, userID string, events []Event, now time.Time, stopped func() bool) error {
	if len(events) == 0 {
		return nil
	}
	yield := false // 一則只送一次。他也用瀏覽器時，先留給金鑰相符的執行個體一起送，見 wait.go
	if to.foreign {
		n, err := dbq.New(s.d.Store.Pool).PushCountActive(ctx, userID)
		if err != nil {
			return err
		}
		if yield = n > 0; yield {
			if devices, err := s.devicesOf(ctx, userID); err != nil || len(devices) == 0 {
				return err
			}
		}
	}
	for _, event := range events {
		if stopped() {
			return nil
		}
		if yield {
			if ready, err := s.abandoned(ctx, userID, event, now); err != nil {
				return err
			} else if !ready {
				continue
			}
		}
		if _, err := s.dispatch(ctx, to.keys, userID, event); err != nil {
			s.d.Log.Error("推播發送失敗", "user_id", userID, "category", event.Category, "err", err)
		}
	}
	return nil
}

// AcquireLease 對應 acquirePushSchedulerLease，和 Node 共用同一列租約。
// 有效期間內只有一個 owner 拿得到，持有者中斷時，其他執行個體等租約過期後可以接手。
func (s *Service) AcquireLease(ctx context.Context, owner string) (bool, error) {
	now := s.d.Now()
	n, err := dbq.New(s.d.Store.Pool).PushAcquireLease(ctx, dbq.PushAcquireLeaseParams{
		LockOwner: owner, Until: now.Add(Lease).UnixMilli(), Now: now.UnixMilli(),
	})
	return n > 0, err
}

// RenewLease 對應 renewPushSchedulerLease。回傳 false 表示租約已經不是自己的，必須停止。
func (s *Service) RenewLease(ctx context.Context, owner string) (bool, error) {
	now := s.d.Now()
	n, err := dbq.New(s.d.Store.Pool).PushRenewLease(ctx, dbq.PushRenewLeaseParams{
		LockOwner: owner, Until: now.Add(Lease).UnixMilli(), Now: now.UnixMilli(),
	})
	return n > 0, err
}

// ReleaseLease 對應 releasePushSchedulerLease，只會清除自己的租約。
func (s *Service) ReleaseLease(ctx context.Context, owner string) error {
	return dbq.New(s.d.Store.Pool).PushReleaseLease(ctx, owner)
}
