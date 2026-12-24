package statsreport

import (
	"context"
	jsonv1 "encoding/json"
	"encoding/json/v2"
	"errors"
	"net/http"
	"slices"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// loadLegacy 對應 getReportSchedule。超出範圍的舊資料在讀取時修正，不改資料庫。
func loadLegacy(ctx context.Context, q *dbq.Queries) (legacySchedule, dbq.SystemSetting, error) {
	row, err := q.SystemSettings(ctx)
	s := legacySchedule{Freq: "off", Hour: 9, Weekday: 1, DayOfMonth: 1, UserIDs: []string{}}
	if errors.Is(err, pgx.ErrNoRows) {
		return s, row, nil
	}
	if err != nil {
		return s, row, err
	}
	if freq := row.ReportScheduleFreq; freq != nil && validFreq(*freq) {
		s.Freq = *freq
	}
	clamp := func(v *int64, low, high int64) int64 {
		if v == nil {
			return low
		}
		return min(high, max(low, *v))
	}
	s.Hour, s.Weekday = clamp(row.ReportScheduleHour, 0, 23), clamp(row.ReportScheduleWeekday, 0, 6)
	s.DayOfMonth = clamp(row.ReportScheduleDayOfMonth, 1, 28)
	var ids []string
	if row.ReportScheduleUserIds != nil && jsonv1.Unmarshal([]byte(*row.ReportScheduleUserIds), &ids) == nil {
		s.UserIDs = append(s.UserIDs, slices.DeleteFunc(ids, func(id string) bool { return id == "" })...)
	}
	return s, row, nil
}

func (s *Service) getLegacy(r *http.Request, _ auth.Identity) (*httpapi.Response, error) {
	current, row, err := loadLegacy(r.Context(), s.queries())
	if err != nil {
		return nil, err
	}
	out := struct {
		Deprecated     bool `json:"deprecated"`
		legacySchedule `json:",inline"`
		LastRun        int64  `json:"lastRun"`
		LastRunText    string `json:"lastRunText"`
		LastSummary    string `json:"lastSummary"`
	}{Deprecated: true, legacySchedule: current}
	if v := row.ReportScheduleLastRun; v != nil && *v != 0 {
		out.LastRun, out.LastRunText = *v, usertime.ISOMillis(*v)
	}
	if v := row.ReportScheduleLastSummary; v != nil {
		out.LastSummary = *v
	}
	return httpapi.JSON(http.StatusOK, out)
}

// putLegacy 修改批次設定並同步到每個人的排程。沒有明確提供 userIds 時，
// 只更新既有排程的時間，不新增、不啟用，也不停用任何人的排程。
func (s *Service) putLegacy(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	input := readAny(r.Body)
	var next legacySchedule
	err := s.d.Store.InTx(r.Context(), func(tx pgx.Tx) error {
		if err := store.LockOwner(r.Context(), tx, "report-schedules", "legacy"); err != nil {
			return err
		}
		q := dbq.New(tx)
		current, _, err := loadLegacy(r.Context(), q)
		if err != nil {
			return err
		}
		var listed bool
		if next, listed, err = parseLegacy(input, current); err != nil {
			return err
		}
		if listed {
			found, err := q.StatsReportHoldUsers(r.Context(), next.UserIDs)
			if err != nil {
				return err
			}
			next.UserIDs = slices.DeleteFunc(next.UserIDs, func(id string) bool { return !slices.Contains(found, id) })
		}
		return s.syncLegacy(r.Context(), q, next, listed, id.OwnerID)
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, struct {
		Success        bool `json:"success"`
		legacySchedule `json:",inline"`
	}{true, next})
}

func (s *Service) syncLegacy(ctx context.Context, q *dbq.Queries, next legacySchedule, listed bool, by string) error {
	now := s.d.NowMS()
	list, err := json.Marshal(next.UserIDs)
	if err != nil {
		return err
	}
	if err := q.StatsReportLegacySettings(ctx, dbq.StatsReportLegacySettingsParams{
		Freq: next.Freq, Hour: next.Hour, Weekday: next.Weekday, DayOfMonth: next.DayOfMonth, UserIds: string(list), NowMs: now, UpdatedBy: by,
	}); err != nil || next.Freq == "off" {
		return err
	}
	if !listed {
		return q.StatsReportLegacyTimes(ctx, dbq.StatsReportLegacyTimesParams{
			Hour: next.Hour, Weekday: next.Weekday, DayOfMonth: next.DayOfMonth, NowMs: now, UserIds: next.UserIDs, Freq: next.Freq,
		})
	}
	for _, user := range next.UserIDs {
		id, err := q.StatsReportLegacyExisting(ctx, dbq.StatsReportLegacyExistingParams{UserID: user, Freq: next.Freq})
		if errors.Is(err, pgx.ErrNoRows) {
			_, err = q.StatsReportInsertSchedule(ctx, dbq.StatsReportInsertScheduleParams{
				ID: newID(now), UserID: user, Freq: next.Freq, Hour: next.Hour, Weekday: next.Weekday, DayOfMonth: next.DayOfMonth, Enabled: 1, NowMs: now,
			})
		} else if err == nil {
			err = q.StatsReportLegacyEnable(ctx, dbq.StatsReportLegacyEnableParams{
				ID: id, Hour: next.Hour, Weekday: next.Weekday, DayOfMonth: next.DayOfMonth, NowMs: now,
			})
		}
		if err != nil {
			return err
		}
	}
	return q.StatsReportLegacyDisableOthers(ctx, dbq.StatsReportLegacyDisableOthersParams{NowMs: now, Freq: next.Freq, UserIds: next.UserIDs})
}
