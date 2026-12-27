package backup

import (
	"context"
	"errors"
	"net/http"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/sealed"
)

type runSummary struct {
	ID               string  `json:"id"`
	Source           string  `json:"source"`
	Status           string  `json:"status"`
	RequestedAt      int64   `json:"requestedAt"`
	StartedAt        *int64  `json:"startedAt"`
	FinishedAt       *int64  `json:"finishedAt"`
	SnapshotID       *string `json:"snapshotId"`
	KnownGaps        int64   `json:"knownGaps"`
	ErrorCode        *string `json:"errorCode"`
	MaintenanceError bool    `json:"maintenanceError"`
}

type resticStatus struct {
	Configured  bool           `json:"configured"`
	Settings    resticSettings `json:"settings"`
	NextRunAt   *int64         `json:"nextRunAt"`
	LastRun     *runSummary    `json:"lastRun"`
	LastSuccess *runSummary    `json:"lastSuccess"`
	// SecretsSealed 代表之後的備份會用備份公鑰替密鑰上鎖，不代表以前的快照也有。
	SecretsSealed bool `json:"secretsSealed"`
}

func summaryOf(r *dbq.ResticBackupRun) *runSummary {
	if r == nil {
		return nil
	}
	return &runSummary{r.ID, r.Source, r.Status, r.RequestedAt, r.StartedAt, r.FinishedAt, r.SnapshotID, r.KnownGaps, r.ErrorCode, r.MaintenanceError}
}

func (s *Service) status(ctx context.Context) (*resticStatus, error) {
	q := s.queries()
	row, err := q.BackupResticSettings(ctx)
	if err != nil {
		return nil, err
	}
	last, err := optional(q.BackupLastRun(ctx))
	if err != nil {
		return nil, err
	}
	success, err := optional(q.BackupLastSuccess(ctx))
	if err != nil {
		return nil, err
	}
	out := &resticStatus{Configured: s.ResticConfigured(), Settings: settingsOf(row), LastRun: summaryOf(last), LastSuccess: summaryOf(success)}
	recipient, err := sealed.Recipient(s.d.Env)
	out.SecretsSealed = recipient != nil && err == nil
	if out.Configured && row.Enabled {
		_, next := resticWindow(s.d.NowMS(), row.IntervalHours)
		out.NextRunAt = &next
	}
	return out, nil
}

// requireRestic 對應 requireResticConfiguration。
func (s *Service) requireRestic() error {
	if !s.ResticConfigured() {
		return resticError("repository_not_configured")
	}
	return sessionURL(s.d.Env)
}

func (h handlers) resticFailure(err error) *httpapi.Response {
	var code resticError
	_ = errors.As(err, &code)
	switch code {
	case "backup_in_progress":
		return noStore(409, map[string]any{"code": string(code), "error": "已有備份等待或執行中。"})
	case "repository_not_configured":
		return noStore(503, map[string]any{"code": string(code), "error": "請先在部署環境設定 Restic 備份庫。"})
	case "database_session_required":
		return noStore(503, map[string]any{"code": string(code), "error": "請設定 PostgreSQL 的維護連線。"})
	}
	h.d.Log.Warn("無法完成備份管理操作", "event", "restic_admin_request_failed", "err", err)
	return noStore(500, map[string]any{"code": "backup_request_failed", "error": "無法完成備份管理操作。"})
}

func (h handlers) resticStatus(r *http.Request, _ auth.Identity) (*httpapi.Response, error) {
	status, err := h.status(r.Context())
	if err != nil {
		return h.resticFailure(err), nil
	}
	return noStore(200, status), nil
}

func (h handlers) resticSettings(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	settings, ok := parseResticSettings(jsin.Read(r.Body, 1<<20))
	if !ok {
		return noStore(400, map[string]any{"code": "invalid_settings", "error": "備份條件無效，至少須保留 8 份快照。"}), nil
	}
	if settings.Enabled {
		if err := h.requireRestic(); err != nil {
			return h.resticFailure(err), nil
		}
	}
	if err := h.queries().BackupSaveResticSettings(r.Context(), dbq.BackupSaveResticSettingsParams{
		Enabled: settings.Enabled, IntervalHours: settings.IntervalHours, Now: h.d.NowMS(),
		RetentionDays: settings.RetentionDays, MinimumSnapshots: settings.MinimumSnapshots,
	}); err != nil {
		return h.resticFailure(err), nil
	}
	h.d.Audit.SensitiveAction(r, id, "restic_backup_settings_update", "success", settings)
	return h.resticStatus(r, id)
}

// resticRequest 對應 requestResticBackup：排入佇列，由排程器在背景執行。
func (h handlers) resticRequest(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	if err := h.requireRestic(); err != nil {
		return h.resticFailure(err), nil
	}
	run := ids.UUID()
	added, err := h.queries().BackupEnqueue(r.Context(), dbq.BackupEnqueueParams{ID: run, Source: "manual", RequestedAt: h.d.NowMS()})
	if err == nil && added == 0 {
		err = resticError("backup_in_progress")
	}
	if err != nil {
		return h.resticFailure(err), nil
	}
	select {
	case h.wake <- struct{}{}:
	default: // 已經有一個通知在等
	}
	h.d.Audit.SensitiveAction(r, id, "restic_backup_requested", "success", map[string]string{"runId": run})
	return noStore(202, map[string]any{"id": run, "status": "queued"}), nil
}
