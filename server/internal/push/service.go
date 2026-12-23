// Package push 管理瀏覽器推播：訂閱、通知種類開關、事件偵測與發送。
// 對應 lib/webPush*.ts。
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
	"time"

	"github.com/es94111/AssetPilot/server/internal/core"
)

// Interval 是背景掃描的間隔，對應 PUSH_SCHEDULE_SCAN_INTERVAL_MS。
const Interval = 5 * time.Minute

// Lease 是掃描租約的有效時間，對應 PUSH_SCHEDULE_LEASE_MS。
const Lease = 15 * time.Minute

// Service 整個程式共用一份，用 From 取得。
type Service struct{ d *core.Deps }

func From(d *core.Deps) *Service { return core.Shared(d, New) }

func New(d *core.Deps) *Service { return &Service{d: d} }

// RunAll 對應 runDuePushEventsForAllUsers：掃描一次所有訂閱者並發送到期的通知，回傳掃描的人數。
//
// 自己取得、延長並釋放租約，呼叫端不必再上鎖。別的執行個體（包括 Node）正在掃描、
// 金鑰和資料庫登記的不同，或這項工作不由 Go 執行時，回傳 0。
// ctx 取消後不再開始新的通知，已經開始的會送完。
func (s *Service) RunAll(ctx context.Context) (int, error) { return 0, errors.New("尚未完成") }

// RunDue 對應 dispatchDuePushEvents：檢查一位使用者到期的通知。
//
// userID 是實際登入的人，timezone 是他的時區。每人至少隔 60 秒才檢查一次。
// 工作交給 d.Tasks，不會拖慢目前的請求，失敗只寫紀錄。
func (s *Service) RunDue(userID, timezone string) {}

// AcquireLease 對應 acquirePushSchedulerLease，和 Node 共用同一列租約。
// 有效期間內只有一個 owner 拿得到，持有者中斷時，其他執行個體等租約過期後可以接手。
func (s *Service) AcquireLease(ctx context.Context, owner string) (bool, error) {
	return false, errors.New("尚未完成")
}

// RenewLease 對應 renewPushSchedulerLease。回傳 false 表示租約已經不是自己的，必須停止。
func (s *Service) RenewLease(ctx context.Context, owner string) (bool, error) {
	return false, errors.New("尚未完成")
}

// ReleaseLease 對應 releasePushSchedulerLease，只會清除自己的租約。
func (s *Service) ReleaseLease(ctx context.Context, owner string) error {
	return errors.New("尚未完成")
}
