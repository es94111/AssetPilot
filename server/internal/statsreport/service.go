// Package statsreport 產生統計信，並依排程寄出，對應 lib/scheduler.ts 與 lib/statsEmailReport.ts。
//
// 其他套件的用法：
//
//	statsreport.From(d).RunDue(userID, timezone) // 已登入的請求順便檢查到期的排程
//
// 要不要由 Go 執行（config.GoRuns(d.Env, config.JobReports)）由呼叫端判斷。
package statsreport

import (
	"context"
	"errors"
	"time"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
)

// Service 整個程式共用一份，用 From 取得。
type Service struct{ d *core.Deps }

func From(d *core.Deps) *Service { return core.Shared(d, New) }

func New(d *core.Deps) *Service { return &Service{d: d} }

// Result 對應 runScheduledReportNow 的回傳值。
type Result struct {
	Status   string   `json:"status"`
	Sent     int      `json:"sent"`
	Failed   int      `json:"failed"`
	Skipped  int      `json:"skipped"`
	Provider *string  `json:"provider,omitzero"`
	Channels []string `json:"channels,omitzero"`
	Reason   string   `json:"reason"`
}

// RunDue 對應 runDueSchedulesForUser：寄出這位使用者到期的排程報表。
//
// userID 是實際登入的人，timezone 是他的時區。每人至少隔 30 秒才檢查一次。
// 查詢與寄信都交給 d.Tasks，不會拖慢目前的請求，失敗只寫紀錄。
func (s *Service) RunDue(userID, timezone string) {}

// Due 列出這位使用者在 now 已經到期的排程。
func (s *Service) Due(ctx context.Context, userID, timezone string, now time.Time) ([]dbq.ReportSchedule, error) {
	return nil, errors.New("尚未完成")
}

// ShouldRun 對應 shouldRunSchedule：這個排程在 now 是否該寄出。時區無效時回傳錯誤。
func ShouldRun(row dbq.ReportSchedule, timezone string, now time.Time) (bool, error) {
	return false, errors.New("尚未完成")
}

// RunNow 對應 runScheduledReportNow：立刻執行一個排程，trigger 是寫進摘要的觸發來源。
func (s *Service) RunNow(ctx context.Context, scheduleID, trigger string) (Result, error) {
	return Result{}, errors.New("尚未完成")
}
