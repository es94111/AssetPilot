package keyrotation

import (
	"context"
	"fmt"
	"math"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

type instanceView struct {
	ID              string `json:"id"`
	LastSeenAt      int64  `json:"lastSeenAt"`
	KeyringEnabled  bool   `json:"keyringEnabled"`
	ProtocolVersion int64  `json:"protocolVersion"`
	Online          bool   `json:"online"`
}

type scheduleView struct {
	Purpose         string `json:"purpose"`
	Enabled         bool   `json:"enabled"`
	Paused          bool   `json:"paused"`
	IntervalDays    int64  `json:"intervalDays"`
	NextRunAt       int64  `json:"nextRunAt"`
	LastStartedAt   int64  `json:"lastStartedAt"`
	LastCompletedAt int64  `json:"lastCompletedAt"`
	LastRotationID  string `json:"lastRotationId"`
	RetryCount      int64  `json:"retryCount"`
	RetryAfter      int64  `json:"retryAfter"`
	LastErrorCode   string `json:"lastErrorCode"`
	LastErrorAt     int64  `json:"lastErrorAt"`
	UpdatedAt       int64  `json:"updatedAt"`
	UpdatedBy       string `json:"updatedBy"`
}

type keyView struct {
	KID       string `json:"kid"`
	Purpose   string `json:"purpose"`
	Status    string `json:"status"`
	CreatedAt int64  `json:"createdAt"`
	RetiredAt int64  `json:"retiredAt"`
}

type rotationView struct {
	ID            string `json:"id"`
	Purpose       string `json:"purpose"`
	FromKID       string `json:"fromKid"`
	ToKID         string `json:"toKid"`
	Status        string `json:"status"`
	Scanned       int64  `json:"scanned"`
	Reencrypted   int64  `json:"reencrypted"`
	CreatedAt     int64  `json:"createdAt"`
	UpdatedAt     int64  `json:"updatedAt"`
	CompletedAt   int64  `json:"completedAt"`
	LastErrorCode string `json:"lastErrorCode"`
}

type readinessView struct {
	RotationID string `json:"rotationId"`
	KID        string `json:"kid"`
	Status     string `json:"status"`
	readiness
	IsReady bool `json:"ready"`
}

// Status 對應 getKeyringRotationAdminStatus 的回傳值，不含任何金鑰內容。
type Status struct {
	KeyringEnabled        bool            `json:"keyringEnabled"`
	KeyringErrorCode      string          `json:"keyringErrorCode"`
	ExpectedInstanceCount int64           `json:"expectedInstanceCount"`
	BackupConfirmedAt     int64           `json:"backupConfirmedAt"`
	BackupConfirmedBy     string          `json:"backupConfirmedBy"`
	FreshInstanceCount    int             `json:"freshInstanceCount"`
	Instances             []instanceView  `json:"instances"`
	Schedules             []scheduleView  `json:"schedules"`
	ActiveKeys            []keyView       `json:"activeKeys"`
	Rotations             []rotationView  `json:"rotations"`
	Readiness             []readinessView `json:"readiness"`
}

// Status 對應 getKeyringRotationAdminStatus。
func (s *Service) Status(ctx context.Context) (*Status, error) {
	now, q := s.d.NowMS(), s.pool()
	out := &Status{Instances: []instanceView{}, Schedules: []scheduleView{}, ActiveKeys: []keyView{}, Rotations: []rotationView{}, Readiness: []readinessView{}}
	var err error
	if out.KeyringEnabled, err = s.d.Keys.Enabled(ctx); err != nil {
		out.KeyringEnabled, out.KeyringErrorCode = false, checkFailure(err)
	}
	settings, err := q.RotationSettings(ctx)
	if err != nil && !missing(err) {
		return nil, err
	}
	out.ExpectedInstanceCount = settings.ExpectedInstanceCount
	if out.ExpectedInstanceCount == 0 {
		out.ExpectedInstanceCount = 1
	}
	out.BackupConfirmedAt, out.BackupConfirmedBy = settings.BackupConfirmedAt, settings.BackupConfirmedBy

	instances, err := q.RotationListInstances(ctx, now-day.Milliseconds())
	if err != nil {
		return nil, err
	}
	for _, i := range instances {
		online := now-i.LastSeenAt <= heartbeatTTL.Milliseconds()
		if online {
			out.FreshInstanceCount++
		}
		out.Instances = append(out.Instances, instanceView{textx.Slice(i.InstanceID, 8), i.LastSeenAt, i.KeyringEnabled == 1, i.ProtocolVersion, online})
	}
	schedules, err := q.RotationListSchedules(ctx)
	if err != nil {
		return nil, err
	}
	for _, r := range schedules {
		out.Schedules = append(out.Schedules, scheduleView{
			r.Purpose, r.Enabled == 1, r.Paused == 1, r.IntervalDays, r.NextRunAt, r.LastStartedAt, r.LastCompletedAt,
			r.LastRotationID, r.RetryCount, r.RetryAfter, r.LastErrorCode, r.LastErrorAt, r.UpdatedAt, r.UpdatedBy,
		})
	}
	keys, err := q.RotationListKeys(ctx)
	if err != nil {
		return nil, err
	}
	for _, k := range keys {
		out.ActiveKeys = append(out.ActiveKeys, keyView{k.Kid, k.Purpose, k.Status, k.CreatedAt, k.RetiredAt})
	}
	jobs, err := q.RotationListJobs(ctx)
	if err != nil {
		return nil, err
	}
	for _, j := range jobs {
		out.Rotations = append(out.Rotations, rotationView{
			j.ID, j.Purpose, j.FromKid, j.ToKid, j.Status, j.ScannedCount, j.ReencryptedCount, j.CreatedAt, j.UpdatedAt, j.CompletedAt, j.LastErrorCode,
		})
	}
	for _, p := range keyring.Purposes {
		job, err := s.current(ctx, p)
		if err != nil {
			return nil, err
		}
		if job == nil || job.Status != prepared {
			continue
		}
		state, err := s.readiness(ctx, q, job.Purpose, job.ToKid, out.ExpectedInstanceCount, now)
		if err != nil {
			return nil, err
		}
		out.Readiness = append(out.Readiness, readinessView{job.ID, job.ToKid, job.Status, state, state.satisfied()})
	}
	return out, nil
}

// settingsInput 是檢查過的設定。
type settingsInput struct {
	expected  int64
	confirmed bool
	schedules []scheduleInput
}

type scheduleInput struct {
	purpose string
	enabled bool
	days    int64
}

// whole 對應 Number.isInteger 加上範圍檢查。
func whole(v any, limit float64) (int64, bool) {
	n, ok := v.(float64)
	if !ok || n != math.Trunc(n) || n < 1 || n > limit {
		return 0, false
	}
	return int64(n), true
}

// parseSettings 對應 updateKeyringRotationSettings 開頭的檢查，順序和錯誤文字相同。
func parseSettings(body map[string]any) (in settingsInput, err error) {
	var ok bool
	if in.expected, ok = whole(body["expectedInstanceCount"], maxInstances); !ok {
		return in, fail("INVALID_INSTANCE_COUNT", fmt.Sprintf("Expected instance count must be between 1 and %d", maxInstances))
	}
	confirmed, isBool := body["backupConfirmed"].(bool)
	list, isList := body["schedules"].([]any)
	if !isBool || !isList || len(list) != len(keyring.Purposes) {
		return in, fail("INVALID_ROTATION_SETTINGS", "Invalid automatic rotation settings")
	}
	in.confirmed = confirmed
	seen := map[string]bool{}
	for _, item := range list {
		row, _ := item.(map[string]any)
		purpose, _ := row["purpose"].(string)
		enabled, isBool := row["enabled"].(bool)
		days, valid := whole(row["intervalDays"], maxDays)
		if !supported(purpose) || seen[purpose] || !isBool || !valid {
			return in, fail("INVALID_ROTATION_SETTINGS", "Invalid automatic rotation schedule")
		}
		seen[purpose] = true
		in.schedules = append(in.schedules, scheduleInput{purpose, enabled, days})
	}
	return in, nil
}

// saveSettings 對應 updateKeyringRotationSettings 的寫入。
func (s *Service) saveSettings(ctx context.Context, in settingsInput, userID string) error {
	enabling := false
	for _, row := range in.schedules {
		enabling = enabling || row.enabled
	}
	if enabling {
		enabled, err := s.d.Keys.Enabled(ctx)
		if err != nil {
			return err
		}
		if !enabled {
			return fail("KEYRING_DISABLED", "Keyring must be enabled before automatic rotation")
		}
	}
	return s.queued(ctx, settingsLock, func(q *dbq.Queries) error {
		now := s.d.NowMS()
		settings, err := q.RotationSettings(ctx)
		if err != nil && !missing(err) {
			return err
		}
		confirmedAt, confirmedBy := settings.BackupConfirmedAt, settings.BackupConfirmedBy
		if in.confirmed {
			confirmedAt, confirmedBy = now, userID
		}
		if enabling && confirmedAt <= 0 {
			return fail("BACKUP_NOT_CONFIRMED", "Confirm that database backups are configured and tested before enabling scheduled rotation")
		}
		if err := q.RotationSaveSettings(ctx, dbq.RotationSaveSettingsParams{
			Expected: in.expected, ConfirmedAt: confirmedAt, ConfirmedBy: confirmedBy, Now: now, UpdatedBy: userID,
		}); err != nil {
			return err
		}
		for _, row := range in.schedules {
			// 鎖住這一列，剛好做完的輪替排定的下一次時間才不會被舊的值蓋掉。
			old, err := q.RotationLockSchedule(ctx, row.purpose)
			if err != nil && !missing(err) {
				return err
			}
			next := old.NextRunAt
			if row.enabled {
				if _, err := q.KeyringActiveKey(ctx, row.purpose); missing(err) {
					return fail("ACTIVE_KEY_MISSING", fmt.Sprintf("No active %s key is available", row.purpose))
				} else if err != nil {
					return err
				}
				if old.Enabled != 1 || old.IntervalDays != row.days || next <= 0 {
					next = max(now, old.LastCompletedAt) + row.days*day.Milliseconds()
				}
			}
			if err := q.RotationSaveSchedule(ctx, dbq.RotationSaveScheduleParams{
				Enabled: flag(row.enabled), IntervalDays: row.days, NextRunAt: next, Now: now, UpdatedBy: userID, Purpose: row.purpose,
			}); err != nil {
				return err
			}
		}
		return nil
	})
}

// setPaused 對應 setKeyringRotationPaused。進行中的重新加密會在這一批做完後停下來。
func (s *Service) setPaused(ctx context.Context, purpose string, pause bool, userID string) error {
	return s.queued(ctx, operationsLock, func(q *dbq.Queries) error {
		now := s.d.NowMS()
		arg := dbq.RotationSetPausedParams{Now: now, UpdatedBy: userID, Purpose: purpose}
		if pause {
			arg.Paused, arg.Code, arg.ErrorAt = 1, "ADMIN_PAUSED", now
		}
		n, err := q.RotationSetPaused(ctx, arg)
		if err != nil {
			return err
		}
		if n == 0 {
			return fail("SCHEDULE_NOT_FOUND", "Automatic rotation schedule was not found")
		}
		if pause {
			return q.RotationAdminPauseJob(ctx, dbq.RotationAdminPauseJobParams{Now: now, Purpose: purpose})
		}
		return q.RotationAdminResumeJob(ctx, dbq.RotationAdminResumeJobParams{Now: now, Purpose: purpose})
	})
}
