// Package statsreport 產生統計信，並依排程寄出，對應 lib/scheduler.ts 與 lib/statsEmailReport.ts。
// 也登記排程報表的後台與個人設定 API（report_schedules 資料表）。
//
// 其他套件的用法：
//
//	statsreport.From(d).RunAll(ctx)              // 背景排程檢查所有人，到時間就寄
//	statsreport.From(d).RunDue(userID, timezone) // 已登入的請求順便檢查到期的排程
//
// 要不要由 Go 執行（config.GoRuns(d.Env, config.JobReports)）由呼叫端判斷。
package statsreport

import (
	"context"
	"time"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/mailer"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// checkInterval 是同一位使用者兩次檢查的最短間隔，對應 USER_SCHEDULE_CHECK_COOLDOWN_MS。
const checkInterval = 30 * time.Second

// Interval 是背景排程多久檢查一次所有人的排程，retryInterval 是同一份不能寄時隔多久再試。
const (
	Interval      = time.Minute
	retryInterval = 10 * time.Minute
)

// sender 由 mailer.Service 實作，測試換成記憶體裡的替身。
type sender interface {
	ActiveProviders() mailer.Providers
	SendStatsEmail(context.Context, mailer.Message) (mailer.Delivery, error)
}

// Service 整個程式共用一份，用 From 取得。
type Service struct {
	d       *core.Deps
	mail    sender
	checked *httpapi.Cooldown // 每位使用者
	tried   *httpapi.Cooldown // 每一份排程，只有背景排程用
}

func From(d *core.Deps) *Service { return core.Shared(d, New) }

func New(d *core.Deps) *Service {
	return &Service{d: d, mail: mailer.From(d), checked: httpapi.NewCooldown(checkInterval, 10_000), tried: httpapi.NewCooldown(retryInterval, 10_000)}
}

func (s *Service) queries() *dbq.Queries { return dbq.New(s.d.Store.Pool) }

// RunDue 對應 runDueSchedulesForUser：寄出這位使用者到期的排程報表。
//
// userID 是實際登入的人，timezone 是他的時區。每人至少隔 30 秒才檢查一次。
// 查詢與寄信都交給 d.Tasks，不會拖慢目前的請求，失敗只寫紀錄。
func (s *Service) RunDue(userID, timezone string) {
	now := s.d.Now()
	if userID == "" || !s.checked.TryAcquire(userID, now) {
		return
	}
	s.d.Tasks.Go("reports", func(ctx context.Context) error {
		rows, err := s.Due(ctx, userID, timezone, now)
		if err != nil {
			s.checked.Clear() // 沒有檢查成功，下一個請求就再試一次
			return err
		}
		for _, row := range rows {
			due := func(row dbq.ReportSchedule) (bool, error) { return ShouldRun(row, timezone, now) }
			if _, err := s.run(ctx, row.ID, "使用者操作", due); err != nil {
				s.d.Log.Error("排程報表執行失敗", "schedule", row.ID, "err", err)
			}
		}
		return nil
	})
}

// RunAll 寄出所有人到期的排程，由背景排程每分鐘呼叫。v6 只有 RunDue，那天沒有人打開網站就不會寄。
//
// 和 RunDue 同時執行也不會重複，每一份都要先領取，見 run。一份排程不能寄時（例如還沒設定寄信服務），
// 隔一段時間才再試，不會每分鐘改寫一次摘要。
func (s *Service) RunAll(ctx context.Context) error {
	now := s.d.Now()
	rows, err := s.queries().StatsReportEveryEnabled(ctx)
	if err != nil {
		return err
	}
	for _, row := range rows {
		schedule, timezone := row.ReportSchedule, row.Timezone
		due, err := ShouldRun(schedule, timezone, now)
		if err == nil && due && s.tried.TryAcquire(schedule.ID, now) {
			_, err = s.run(ctx, schedule.ID, "定時", func(row dbq.ReportSchedule) (bool, error) { return ShouldRun(row, timezone, now) })
		}
		if ctx.Err() != nil {
			return ctx.Err()
		}
		if err != nil {
			s.d.Log.Error("排程報表執行失敗", "schedule", schedule.ID, "err", err)
		}
	}
	return nil
}

// Due 列出這位使用者在 now 已經到期的排程。
func (s *Service) Due(ctx context.Context, userID, timezone string, now time.Time) ([]dbq.ReportSchedule, error) {
	rows, err := s.queries().StatsReportEnabledSchedules(ctx, userID)
	if err != nil {
		return nil, err
	}
	due := []dbq.ReportSchedule{}
	for _, row := range rows {
		ok, err := ShouldRun(row, timezone, now)
		if err != nil {
			return nil, err
		}
		if ok {
			due = append(due, row)
		}
	}
	return due, nil
}

// ShouldRun 對應 shouldRunSchedule：這個排程在 now 是否該寄出。時區無效時回傳錯誤。
//
// 當地時間要到排定的時分，而且當地的今天還沒有執行過。比日期而不是比時刻：Node 推算的當地 00:00，
// 在調整夏令時間的那一天會差一小時，每分鐘檢查時就會重寄或漏寄。
func ShouldRun(row dbq.ReportSchedule, timezone string, now time.Time) (bool, error) {
	if row.Enabled == 0 || row.NotifyEmail == 0 {
		return false, nil
	}
	timezone = zoneOr(timezone)
	local, err := usertime.Parts(now, timezone)
	if err != nil {
		return false, err
	}
	if int64(local.Hour*60+local.Minute) < row.Hour*60+row.Minute {
		return false, nil
	}
	switch row.Freq {
	case daily:
	case weekly:
		if int64(local.Weekday) != row.Weekday {
			return false, nil
		}
	case monthly:
		day := row.DayOfMonth
		if day == 0 { // 每月最後一天
			day = int64(time.Date(local.Year, time.Month(local.Month)+1, 0, 0, 0, 0, 0, time.UTC).Day())
		}
		if int64(local.Day) != day {
			return false, nil
		}
	default:
		return false, nil
	}
	last, err := usertime.Parts(time.UnixMilli(row.LastRun), timezone)
	return err == nil && dayNumber(last) < dayNumber(local), err
}

func dayNumber(p usertime.TimeParts) int { return p.Year*10000 + p.Month*100 + p.Day }
