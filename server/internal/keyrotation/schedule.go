package keyrotation

import (
	"context"
	"crypto/rand"
	"errors"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/store"
)

func flag(on bool) int64 {
	if on {
		return 1
	}
	return 0
}

// checkFailure 對應兩處相同的 catch：設定有問題，還是檢查本身失敗。
func checkFailure(err error) string {
	var config keyring.ConfigurationError
	if errors.As(err, &config) {
		return "KEYRING_CONFIGURATION_FAILED"
	}
	return "KEYRING_CHECK_FAILED"
}

// Heartbeat 對應 reportInstanceHeartbeat：回報這個執行個體還在，以及讀不讀得到等待啟用的新金鑰。
//
// 不管輪替由誰執行，每個執行個體都要回報。沒有回報的話，由 Node 執行的輪替不會知道 Go 也在使用金鑰。
func (s *Service) Heartbeat(ctx context.Context) error {
	enabled, err := s.d.Keys.Enabled(ctx)
	if err != nil && (ctx.Err() != nil || store.IsUnavailable(err)) {
		return err
	}
	code := "KEYRING_DISABLED"
	if err != nil {
		enabled, code = false, checkFailure(err)
	}
	self, now, q := s.instance(), s.d.NowMS(), s.pool()
	if err := q.RotationHeartbeat(ctx, dbq.RotationHeartbeatParams{
		InstanceID: self.id, StartedAt: self.started, Now: now, KeyringEnabled: flag(enabled), ProtocolVersion: protocolVersion,
	}); err != nil {
		return err
	}
	jobs, err := q.RotationPrepared(ctx)
	if err != nil {
		return err
	}
	for _, job := range jobs {
		problem := code
		if enabled {
			problem = s.canRead(ctx, job)
		}
		if err := q.RotationReportReady(ctx, dbq.RotationReportReadyParams{
			InstanceID: self.id, Purpose: job.Purpose, Kid: job.ToKid, Ready: flag(problem == ""), CheckedAt: s.d.NowMS(), ErrorCode: problem,
		}); err != nil {
			return err
		}
	}
	if err := q.RotationForgetReadiness(ctx, now-day.Milliseconds()); err != nil {
		return err
	}
	return q.RotationForgetInstances(ctx, now-7*day.Milliseconds())
}

// canRead 對應 selfTestPendingKey，準備好時回傳空字串，否則是原因。
func (s *Service) canRead(ctx context.Context, job dbq.KeyringRotation) string {
	if s.silentNode() {
		return "NODE_STILL_RUNNING" // 不知道後面的 Node 讀不讀得到，見套件註解
	}
	purpose := keyring.Purpose(job.Purpose)
	key, err := s.d.Keys.Pending(ctx, purpose, job.ToKid)
	if err == nil {
		defer clear(key.Secret)
		err = keyring.Probe(rand.Text(), key, purpose)
	}
	if err == nil {
		return ""
	}
	if code := checkFailure(err); code == "KEYRING_CONFIGURATION_FAILED" {
		return code
	}
	return "PENDING_KEY_SELF_TEST_FAILED"
}

func (s *Service) readiness(ctx context.Context, q *dbq.Queries, purpose, kid string, expected, now int64) (readiness, error) {
	row, err := q.RotationReadiness(ctx, dbq.RotationReadinessParams{Purpose: purpose, Kid: kid, Since: now - heartbeatTTL.Milliseconds()})
	return readiness{
		Expected: expected, Observed: row.Observed, Ready: row.Ready, Failed: row.Failed,
		Pending: row.Observed - row.Ready - row.Failed,
	}, err
}

// current 對應 currentRotation，沒有進行中的輪替時回傳 nil。
func (s *Service) current(ctx context.Context, p keyring.Purpose) (*dbq.KeyringRotation, error) {
	job, err := s.pool().RotationCurrent(ctx, string(p))
	if missing(err) {
		return nil, nil
	}
	return &job, err
}

// Tick 對應 runSchedulerTick：檢查每種用途該不該輪替，該做就做到完。
//
// 只有 ASSETPILOT_GO_JOBS 列出 keyring 時才能呼叫。一種用途失敗不影響其他用途，失敗會記在排程上，
// 只有連心跳都寫不進去時才回傳錯誤。
func (s *Service) Tick(ctx context.Context) error {
	if err := s.Heartbeat(ctx); err != nil {
		return err
	}
	if enabled, err := s.d.Keys.Enabled(ctx); err != nil || !enabled {
		return nil // 原因已經由心跳回報
	}
	for _, p := range keyring.Purposes {
		err := s.runPurpose(ctx, p)
		if ctx.Err() != nil {
			return nil // 停止中，做到一半的保持「執行中」
		}
		if err != nil {
			s.failed(ctx, p, err)
		}
	}
	return nil
}

func (s *Service) runnable(ctx context.Context, p keyring.Purpose) (dbq.KeyringRotationSchedule, bool, error) {
	row, err := s.pool().RotationSchedule(ctx, string(p))
	if missing(err) {
		return row, false, nil
	}
	return row, err == nil && row.Enabled == 1 && row.Paused != 1, err
}

// errNotDue 代表上鎖後發現別的執行個體已經做過了。
var errNotDue = errors.New("還沒到輪替的時間")

// runPurpose 對應 runPurposeSchedule。
func (s *Service) runPurpose(ctx context.Context, p keyring.Purpose) error {
	schedule, ok, err := s.runnable(ctx, p)
	now := s.d.NowMS()
	if err != nil || !ok || schedule.RetryAfter > now {
		return err
	}
	job, err := s.current(ctx, p)
	if err != nil {
		return err
	}
	if job == nil && schedule.LastRotationID != "" {
		// 上次做完重新加密，還沒更新排程就停止了。
		previous, err := s.pool().RotationJob(ctx, schedule.LastRotationID)
		if err != nil && !missing(err) {
			return err
		}
		if previous.Status == completed {
			if err := s.finished(ctx, p, previous); err != nil {
				return err
			}
			if schedule, ok, err = s.runnable(ctx, p); err != nil || !ok {
				return err
			}
		}
	}
	if job == nil && schedule.NextRunAt > now {
		return nil
	}
	if s.silentNode() && (job == nil || job.Status == prepared) {
		s.warnOnce.Do(func() {
			s.d.Log.Warn("後面還有 Node 在執行，暫不輪替金鑰。移除 LEGACY_URL 後會自動繼續", "event", "keyring_rotation_blocked", "purpose", p)
		})
		return nil
	}
	if job == nil {
		if job, err = s.begin(ctx, p, schedule); err != nil || job == nil {
			return err
		}
	}
	if err := s.pool().RotationScheduleStarted(ctx, dbq.RotationScheduleStartedParams{
		RotationID: job.ID, StartedAt: job.CreatedAt, Now: s.d.NowMS(), Purpose: string(p),
	}); err != nil {
		return err
	}
	if job.Status == prepared {
		if err := s.activateWhenReady(ctx, *job, now); err != nil && !hasCode(err, "ROTATION_NOT_PREPARED") {
			return err
		}
		if job, err = s.current(ctx, p); err != nil || job == nil || job.Status == prepared {
			return err
		}
	}
	progress, err := s.Run(ctx, job.ID, nil, func(ctx context.Context) (bool, error) {
		row, err := s.pool().RotationSchedule(ctx, string(p))
		return row.Paused != 1, err
	})
	if err != nil || progress.Status != completed {
		return err
	}
	done, err := s.pool().RotationJob(ctx, job.ID)
	if err != nil {
		return err
	}
	return s.finished(ctx, p, done)
}

// begin 建立新的輪替。上鎖後重讀排程，另一個執行個體剛做完時才不會緊接著再輪替一次。
func (s *Service) begin(ctx context.Context, p keyring.Purpose, seen dbq.KeyringRotationSchedule) (*dbq.KeyringRotation, error) {
	id, err := s.prepare(ctx, p, func(q *dbq.Queries) error {
		row, err := q.RotationSchedule(ctx, string(p))
		if err != nil {
			return err
		}
		if row.Enabled != 1 || row.Paused == 1 || row.LastRotationID != seen.LastRotationID || row.NextRunAt > s.d.NowMS() {
			return errNotDue
		}
		return nil
	})
	if errors.Is(err, errNotDue) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	s.d.Log.Info("開始輪替金鑰", "event", "keyring_rotation_prepared", "purpose", p, "rotationId", id)
	if err := s.Heartbeat(ctx); err != nil { // 立刻回報自己讀得到，不必等下一次
		return nil, err
	}
	return s.current(ctx, p)
}

// activateWhenReady 在同一個鎖裡確認每個執行個體都準備好才啟用。
// 有人回報讀不到，或等太久還有人沒回報，就暫停這個用途的排程，等管理員處理。
func (s *Service) activateWhenReady(ctx context.Context, job dbq.KeyringRotation, now int64) error {
	var state readiness
	if err := s.activate(ctx, job.ID, func(q *dbq.Queries, job dbq.KeyringRotation) (bool, error) {
		settings, err := q.RotationSettings(ctx)
		if err != nil && !missing(err) {
			return false, err
		}
		state, err = s.readiness(ctx, q, job.Purpose, job.ToKid, settings.ExpectedInstanceCount, s.d.NowMS())
		return err == nil && state.satisfied(), err
	}); err != nil || state.satisfied() {
		return err
	}
	switch {
	case state.Failed > 0:
		return s.pause(ctx, job.Purpose, job.ID, "REPLICA_READINESS_FAILED")
	case now-job.CreatedAt >= readinessGrace.Milliseconds():
		return s.pause(ctx, job.Purpose, job.ID, "REPLICA_READINESS_INCOMPLETE")
	}
	return nil
}

// finished 對應 recordCompletedRotation：排定下一次，並留下稽核。
func (s *Service) finished(ctx context.Context, p keyring.Purpose, job dbq.KeyringRotation) error {
	n, err := s.pool().RotationScheduleCompleted(ctx, dbq.RotationScheduleCompletedParams{
		CompletedAt: job.CompletedAt, Now: s.d.NowMS(), Purpose: string(p), RotationID: job.ID,
	})
	if err != nil || n == 0 {
		return err
	}
	s.d.Log.Info("金鑰輪替完成", "event", "keyring_rotation_completed", "purpose", p, "rotationId", job.ID)
	s.audit(ctx, "keyring.rotation.completed", string(p), job.ID, "")
	return nil
}

type systemAudit struct {
	Purpose    string `json:"purpose"`
	RotationID string `json:"rotation_id"`
	ErrorCode  string `json:"error_code"`
}

// audit 對應 auditSystemEvent。
func (s *Service) audit(ctx context.Context, action, purpose, id, code string) {
	result := "success"
	if strings.HasSuffix(action, ".paused") {
		result = "failure"
	}
	s.d.Audit.WriteOperation(ctx, audit.Entry{
		UserID: "system", Role: "system", Action: action, Result: result, Admin: true, Metadata: systemAudit{purpose, id, code},
	})
}

// pause 對應 pauseForSafetyFailure。已經被暫停時不覆寫原因，也不重複留稽核。
func (s *Service) pause(ctx context.Context, purpose, id, code string) error {
	var n int64
	err := s.queued(ctx, settingsLock, func(q *dbq.Queries) error {
		var err error
		n, err = q.RotationSchedulePaused(ctx, dbq.RotationSchedulePausedParams{Code: code, Now: s.d.NowMS(), Purpose: purpose})
		return err
	})
	if err != nil || n == 0 {
		return err
	}
	s.d.Log.Error("金鑰輪替已暫停，需要管理員處理", "event", "keyring_rotation_paused", "purpose", purpose, "rotationId", id, "code", code)
	s.audit(ctx, "keyring.rotation.paused", purpose, id, code)
	return nil
}

// failed 對應 runSchedulerTick 的 catch 與 scheduleRetryOrPause。
func (s *Service) failed(ctx context.Context, p keyring.Purpose, cause error) {
	if hasCode(cause, "ROTATION_BUSY", "ROTATION_IN_PROGRESS") {
		return // 別的執行個體正在做
	}
	id := ""
	if job, err := s.current(ctx, p); err == nil && job != nil {
		id = job.ID
	}
	code := errorCode(cause)
	s.d.Log.Error("金鑰輪替失敗", "event", "keyring_rotation_run_failed", "purpose", p, "rotationId", id, "code", code, "err", cause)
	if err := s.retryOrPause(ctx, string(p), id, code, transient(cause)); err != nil && ctx.Err() == nil {
		s.d.Log.Error("無法記錄金鑰輪替的失敗", "event", "keyring_rotation_record_failed", "purpose", p, "err", err)
	}
}

func (s *Service) retryOrPause(ctx context.Context, purpose, id, code string, again bool) error {
	exhausted := false
	if again {
		err := s.queued(ctx, settingsLock, func(q *dbq.Queries) error {
			exhausted = false
			row, err := q.RotationLockSchedule(ctx, purpose)
			if missing(err) || err == nil && row.Paused == 1 {
				return nil
			}
			if err != nil {
				return err
			}
			if exhausted = row.RetryCount >= int64(len(retryDelays)); exhausted {
				return nil
			}
			now := s.d.NowMS()
			return q.RotationScheduleRetry(ctx, dbq.RotationScheduleRetryParams{
				RetryCount: row.RetryCount + 1, RetryAfter: now + retryDelays[max(0, row.RetryCount)].Milliseconds(),
				Code: code, Now: now, Purpose: purpose,
			})
		})
		if err != nil || !exhausted {
			return err
		}
		code = "RETRY_LIMIT_EXCEEDED"
	}
	return s.pause(ctx, purpose, id, code)
}
