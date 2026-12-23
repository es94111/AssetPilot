package keyrotation

import (
	"context"
	"errors"
	"fmt"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/keyring"
)

// Preview 對應 RotationPreview。
type Preview struct {
	Purpose   keyring.Purpose
	ActiveKID string
	Rows      int64 // 需要重新加密的資料列
}

// Progress 對應 RotationProgress。
type Progress struct {
	ID          string
	Purpose     keyring.Purpose
	Status      string
	Scanned     int64
	Reencrypted int64
}

func progressOf(job dbq.KeyringRotation) Progress {
	return Progress{job.ID, keyring.Purpose(job.Purpose), job.Status, job.ScannedCount, job.ReencryptedCount}
}

func (s *Service) requireEnabled(ctx context.Context) error {
	enabled, err := s.d.Keys.Enabled(ctx)
	if err == nil && !enabled {
		err = fail("KEYRING_DISABLED", "Keyring 尚未啟用；先完成支援新舊格式的部署，再設定 KEYRING_ENABLE=true。")
	}
	return err
}

func (s *Service) activeKID(ctx context.Context, p keyring.Purpose) (string, error) {
	if err := s.requireEnabled(ctx); err != nil {
		return "", err
	}
	key, ok, err := s.d.Keys.Active(ctx, p)
	if err != nil {
		return "", err
	}
	if !ok {
		return "", fail("ACTIVE_KEY_MISSING", fmt.Sprintf("找不到 %s 用途的 active key", p))
	}
	clear(key.Secret)
	return key.KID, nil
}

// remaining 對應 countRowsToReencrypt。登入憑證不存在資料庫，不需要重新加密。
func remaining(ctx context.Context, q *dbq.Queries, purpose, kid string) (int64, error) {
	switch keyring.Purpose(purpose) {
	case keyring.PurposeAPIToken:
		return q.RotationWebhooksLeft(ctx, kid)
	case keyring.PurposePhoto:
		return q.RotationPhotoKeysLeft(ctx, kid)
	}
	return 0, nil
}

// Preview 對應 previewKeyRotation，不改任何資料。
func (s *Service) Preview(ctx context.Context, p keyring.Purpose) (Preview, error) {
	kid, err := s.activeKID(ctx, p)
	if err != nil {
		return Preview{}, err
	}
	rows, err := remaining(ctx, s.pool(), string(p), kid)
	return Preview{p, kid, rows}, err
}

// Prepare 對應 prepareKeyRotation：建立一把還沒啟用的新金鑰，回傳輪替的識別碼。
func (s *Service) Prepare(ctx context.Context, p keyring.Purpose) (string, error) {
	return s.prepare(ctx, p, func(*dbq.Queries) error { return nil })
}

// prepare 的 check 在上鎖後執行，回傳錯誤就不建立。
func (s *Service) prepare(ctx context.Context, p keyring.Purpose, check func(*dbq.Queries) error) (string, error) {
	from, err := s.activeKID(ctx, p)
	if err != nil {
		return "", err
	}
	ring, ok := s.d.Keys.(minter)
	if !ok {
		return "", errors.New("這個金鑰環不能產生新的金鑰")
	}
	key, err := ring.NewPending(ctx, p)
	if err != nil {
		return "", err
	}
	id := ids.UUID()
	err = s.exclusive(ctx, operationsLock, busyRotation, func(q *dbq.Queries) error {
		if err := check(q); err != nil {
			return err
		}
		if _, err := q.RotationCurrent(ctx, string(p)); err == nil {
			return fail("ROTATION_IN_PROGRESS", fmt.Sprintf("已有 %s 金鑰輪換工作尚未完成", p))
		} else if !missing(err) {
			return err
		}
		if err := stillActive(ctx, q, string(p), from, "active key 已變更，請重新執行 dry-run"); err != nil {
			return err
		}
		if err := q.KeyringInsertKey(ctx, key); err != nil {
			return err
		}
		return q.RotationInsert(ctx, dbq.RotationInsertParams{ID: id, Purpose: string(p), FromKid: from, ToKid: key.Kid, Now: s.d.NowMS()})
	})
	if err != nil {
		return "", err
	}
	return id, nil
}

func stillActive(ctx context.Context, q *dbq.Queries, purpose, kid, message string) error {
	active, err := q.KeyringActiveKey(ctx, purpose)
	if err != nil && !missing(err) {
		return err
	}
	if active.Kid != kid {
		return fail("ACTIVE_KEY_CHANGED", message)
	}
	return nil
}

func (s *Service) load(ctx context.Context, q *dbq.Queries, id string) (dbq.KeyringRotation, error) {
	job, err := q.RotationJob(ctx, id)
	if missing(err) {
		err = fail("ROTATION_NOT_FOUND", "找不到指定的輪換工作")
	}
	return job, err
}

// Activate 對應 activatePreparedRotation：把新金鑰換成使用中，舊的改成 previous。
//
// allReady 是操作的人確認過所有執行個體都讀得到新金鑰。自動輪替不用這個，見 activateWhenReady。
func (s *Service) Activate(ctx context.Context, id string, allReady bool) error {
	if !allReady {
		return fail("READINESS_NOT_CONFIRMED", "啟用前必須確認所有執行副本都已支援此 keyring 版本")
	}
	return s.activate(ctx, id, func(*dbq.Queries, dbq.KeyringRotation) (bool, error) { return true, nil })
}

// activate 的 ready 在上鎖後執行，回傳 false 就不啟用，也不算錯誤。
func (s *Service) activate(ctx context.Context, id string, ready func(*dbq.Queries, dbq.KeyringRotation) (bool, error)) error {
	if err := s.requireEnabled(ctx); err != nil {
		return err
	}
	return s.exclusive(ctx, operationsLock, busyRotation, func(q *dbq.Queries) error {
		job, err := q.RotationJob(ctx, id)
		if err != nil && !missing(err) {
			return err
		}
		if job.Status != prepared {
			return fail("ROTATION_NOT_PREPARED", "找不到可啟用的 prepared 輪換工作")
		}
		if err := stillActive(ctx, q, job.Purpose, job.FromKid, "active key 已變更；prepared 輪換未啟用"); err != nil {
			return err
		}
		if ok, err := ready(q, job); err != nil || !ok {
			return err
		}
		if err := q.RotationDemoteActive(ctx, job.Purpose); err != nil {
			return err
		}
		n, err := q.RotationPromote(ctx, dbq.RotationPromoteParams{Kid: job.ToKid, Purpose: job.Purpose, FromStatus: "pending"})
		if err != nil {
			return err
		}
		if n != 1 {
			return fail("PENDING_KEY_MISSING", "prepared key 不存在或狀態不正確")
		}
		return q.RotationSetStatus(ctx, dbq.RotationSetStatusParams{ID: id, Status: running, Now: s.d.NowMS()})
	})
	// Node 這裡會清掉金鑰快取。Go 的快取只存解開後的內容，每次都從資料庫讀狀態，不必清。
}

// Rollback 對應 rollbackKeyRotation：把使用中的金鑰換回原本那一把。
// 已經重新加密的資料用的新金鑰改成 previous，仍然讀得到。
func (s *Service) Rollback(ctx context.Context, id string) error {
	if err := s.requireEnabled(ctx); err != nil {
		return err
	}
	return s.exclusive(ctx, operationsLock, busyRotation, func(q *dbq.Queries) error {
		job, err := s.load(ctx, q, id)
		if err != nil {
			return err
		}
		switch job.Status {
		case rolledBack:
			return nil
		case running, paused, completed:
		default:
			return fail("ROTATION_NOT_ROLLBACKABLE", "此輪換目前不可回滾")
		}
		if err := stillActive(ctx, q, job.Purpose, job.ToKid, "active key 已再次變更；為避免覆蓋新輪換，取消回滾"); err != nil {
			return err
		}
		if err := q.RotationDemoteActive(ctx, job.Purpose); err != nil {
			return err
		}
		n, err := q.RotationPromote(ctx, dbq.RotationPromoteParams{Kid: job.FromKid, Purpose: job.Purpose, FromStatus: "previous"})
		if err != nil {
			return err
		}
		if n != 1 {
			return fail("PREVIOUS_KEY_MISSING", "原 active key 不存在，無法回滾")
		}
		return q.RotationSetStatus(ctx, dbq.RotationSetStatusParams{ID: id, Status: rolledBack, Now: s.d.NowMS()})
	})
}

// Progress 對應 getRotationProgress。
func (s *Service) Progress(ctx context.Context, id string) (Progress, error) {
	job, err := s.load(ctx, s.pool(), id)
	return progressOf(job), err
}

// Run 對應 runKeyRotation：從上次停下的地方繼續重新加密，直到做完、被暫停或失敗。
//
// 每一批做完呼叫 report，開始下一批前先問 proceed，回傳 false 就暫停。兩個都可以是 nil。
// ctx 取消時立刻返回並保持「執行中」，下次啟動會接著做。失敗時改成暫停並記下原因，再呼叫一次就會續跑。
func (s *Service) Run(ctx context.Context, id string, report func(Progress), proceed func(context.Context) (bool, error)) (Progress, error) {
	if err := s.requireEnabled(ctx); err != nil {
		return Progress{}, err
	}
	job, err := s.load(ctx, s.pool(), id)
	if err != nil {
		return Progress{}, err
	}
	switch job.Status {
	case paused:
		if err := s.pool().RotationResume(ctx, dbq.RotationResumeParams{ID: id, Now: s.d.NowMS()}); err != nil {
			return Progress{}, err
		}
	case running, completed:
	default:
		return Progress{}, fail("ROTATION_NOT_RESUMABLE", "此輪換尚未啟用或已結束，無法續跑")
	}
	for {
		more, err := s.step(ctx, id, proceed)
		if err != nil {
			return Progress{}, s.stopped(ctx, id, err)
		}
		if report != nil || !more {
			p, err := s.Progress(ctx, id)
			if err != nil || !more {
				return p, err
			}
			report(p)
		}
	}
}

func (s *Service) step(ctx context.Context, id string, proceed func(context.Context) (bool, error)) (more bool, err error) {
	if proceed != nil {
		if ok, err := proceed(ctx); err != nil {
			return false, err
		} else if !ok {
			return false, s.pool().RotationStop(ctx, dbq.RotationStopParams{ID: id, Now: s.d.NowMS()})
		}
	}
	return s.batch(ctx, id)
}

// stopped 記下失敗的原因。資料庫連不上時記不了也沒關係，狀態仍是執行中，下一輪會續跑。
func (s *Service) stopped(ctx context.Context, id string, err error) error {
	if ctx.Err() != nil {
		return ctx.Err()
	}
	if hasCode(err, "ROTATION_BUSY") { // 另一個執行個體正在做
		return err
	}
	var known *Error
	code := "ROTATION_BATCH_FAILED"
	if errors.As(err, &known) {
		code = known.Code
	} else if source := sourceCode(err); source != "" {
		code = source
	}
	if saveErr := s.pool().RotationFail(ctx, dbq.RotationFailParams{ID: id, Code: code, Now: s.d.NowMS()}); saveErr != nil {
		s.d.Log.Warn("無法記錄金鑰輪替失敗的原因", "event", "keyring_rotation_mark_failed", "rotationId", id, "err", saveErr)
	}
	if known != nil {
		return err
	}
	return &Error{Code: "ROTATION_BATCH_FAILED", Message: "批次重加密失敗；工作已暫停，修正問題後可用 --resume 續跑。", Cause: err}
}
