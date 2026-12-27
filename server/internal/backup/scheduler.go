package backup

import (
	"context"
	"errors"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/store"
)

// Restic 的排程、佇列與執行紀錄，對應 lib/resticBackupScheduler.ts。

const (
	// backupLock 和 Node 的 backupLock 相同，過渡期兩邊只有一個會備份。
	backupLock = "assetpilot:restic-backup"
	pruneEvery = 7 * 24 * time.Hour
)

var runID = regexp.MustCompile(`^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$`)

// ResticConfigured 回答是否設定了備份庫。沒有設定時不必啟動排程。
func (s *Service) ResticConfigured() bool { return resticRepository(s.d.Env) != nil }

// ResticWake 在管理員手動要求備份時收到通知，對應 wakeResticBackupScheduler。
func (s *Service) ResticWake() <-chan struct{} { return s.wake }

// ResticTick 對應 runResticBackupTick，做一輪檢查，到時間或有人要求才備份。
//
// 排程器的寫法，只有 config.GoRuns(env, config.JobRestic) 且 ResticConfigured 時才啟動：
//
//	s, ticker := backup.From(d), time.NewTicker(30*time.Second)
//	for {
//		if err := s.ResticTick(ctx); err != nil { 寫進紀錄 }
//		select {
//		case <-ctx.Done(): return
//		case <-ticker.C:
//		case <-s.ResticWake(): // 管理員按了立即備份
//		}
//	}
//
// ctx 要在一收到停止訊號時就取消，不能用 tasks.Group 的 ctx，那個要等期限到了才取消。取消後最多
// 15 秒會結束子程序並清掉暫存檔，被中斷的備份保持「執行中」，下次啟動會接續。
// 備份本身失敗會記在執行紀錄，不會回傳錯誤。同時呼叫時只有一個會執行，其他立刻返回。
func (s *Service) ResticTick(ctx context.Context) error {
	if !s.ticking.TryLock() {
		return nil
	}
	defer s.ticking.Unlock()
	return s.tick(ctx, resticRepository(s.d.Env), s.d.NowMS())
}

func (s *Service) queries() *dbq.Queries { return dbq.New(s.d.Store.Pool) }

func optional[T any](v T, err error) (*T, error) {
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	return &v, nil
}

func activeRun(ctx context.Context, q *dbq.Queries) (*dbq.ResticBackupRun, error) {
	return optional(q.BackupActiveRun(ctx))
}

// pendingSlot 回傳到了時間、還沒有紀錄的時段。
func pendingSlot(ctx context.Context, q *dbq.Queries, now int64) (*int64, error) {
	settings, err := q.BackupResticSettings(ctx)
	if err != nil || !settings.Enabled {
		return nil, err
	}
	slot, _ := resticWindow(now, settings.IntervalHours)
	if slot < settings.ScheduleStartedAt {
		return nil, nil
	}
	if taken, err := q.BackupSlotTaken(ctx, slot); err != nil || taken {
		return nil, err
	}
	return &slot, nil
}

func nextRun(ctx context.Context, q *dbq.Queries, now int64) (*dbq.ResticBackupRun, error) {
	slot, err := pendingSlot(ctx, q, now)
	if err != nil {
		return nil, err
	}
	if slot != nil {
		if _, err := q.BackupEnqueue(ctx, dbq.BackupEnqueueParams{ID: ids.UUID(), Source: "scheduled", ScheduledFor: slot, RequestedAt: now}); err != nil {
			return nil, err
		}
	}
	return activeRun(ctx, q)
}

// sessionURL 確認維護用的連線可以持有工作階段鎖，不會真的連線。對應 createMaintenanceClient。
func sessionURL(env config.Env) error {
	raw := env.Get("DIRECT_URL")
	if strings.TrimSpace(raw) == "" {
		raw = env.Get("DATABASE_URL")
	}
	if _, pooler, err := store.NormalizeURL(raw); err != nil || pooler {
		return resticError("database_session_required")
	}
	return nil
}

func (s *Service) tick(ctx context.Context, repo *resticRepo, now int64) error {
	if repo == nil || ctx.Err() != nil {
		return nil
	}
	q := s.queries()
	if active, err := activeRun(ctx, q); err != nil {
		return err
	} else if active == nil {
		if slot, err := pendingSlot(ctx, q, now); err != nil || slot == nil {
			return err
		}
	}
	conn, err := s.maintenanceConn(ctx)
	if err != nil {
		if ctx.Err() != nil {
			return nil
		}
		failed, err := s.connectionFailed(ctx, now)
		if err != nil || failed == nil {
			return err
		}
		// 資料庫的維護連線中斷時，restic 自己的鎖仍會保護備份庫。這裡只回收空間，不動成功的快照。
		s.maintain(ctx, repo, failed.ID, false)
		return nil
	}
	defer func() {
		ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), 5*time.Second)
		defer cancel()
		_ = conn.Close(ctx) // 同時放開兩把鎖
	}()
	// 還原可能換掉執行紀錄，所以備份期間也持有還原鎖，直到結果寫入為止。
	for _, name := range []string{backupLock, restoreLock} {
		var locked bool
		if err := conn.QueryRow(ctx, "SELECT pg_try_advisory_lock(hashtextextended($1, 0))", name).Scan(&locked); err != nil || !locked {
			return err
		}
	}
	run, err := nextRun(ctx, q, now)
	if err != nil || run == nil {
		return err
	}
	return s.execute(ctx, repo, run, conn)
}

func (s *Service) maintenanceConn(ctx context.Context) (*pgx.Conn, error) {
	conn, err := store.OpenDirect(ctx, s.d.Env)
	if err != nil {
		return nil, err
	}
	if cfg := conn.Config(); store.IsTransactionPooler(cfg.Host, cfg.Port) {
		_ = conn.Close(ctx)
		return nil, resticError("database_session_required")
	}
	// 上傳期間這條連線只用來持有鎖，是閒置的。部署者設定閒置期限時會被中斷，備份永遠做不完。
	// PostgreSQL 14 起才有這個設定，沒有時會略過。
	if _, err := conn.Exec(ctx, "SELECT set_config(name, '0', false) FROM pg_settings WHERE name = 'idle_session_timeout'"); err != nil {
		_ = conn.Close(ctx)
		return nil, err
	}
	return conn, nil
}

// connectionFailed 對應 recordMaintenanceConnectionFailure，讓管理員看得到失敗的原因。
func (s *Service) connectionFailed(ctx context.Context, now int64) (run *dbq.ResticBackupRun, err error) {
	err = s.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		run = nil
		q := dbq.New(tx)
		locked, err := q.BackupTryLocks(ctx, dbq.BackupTryLocksParams{Backup: backupLock, Restore: restoreLock})
		if err != nil || !locked {
			return err
		}
		if run, err = nextRun(ctx, q, now); err != nil || run == nil {
			return err
		}
		return s.fail(ctx, q, run.ID, resticError("database_connection_failed"))
	})
	return run, err
}

func (s *Service) fail(ctx context.Context, q *dbq.Queries, id string, cause error) error {
	code := resticError("backup_failed")
	_ = errors.As(cause, &code)
	now, text := s.d.NowMS(), string(code)
	s.d.Log.Warn("Restic 備份失敗", "event", "restic_backup_failed", "runId", id, "code", text)
	return q.BackupRunFailed(ctx, dbq.BackupRunFailedParams{Now: &now, Code: &text, ID: id})
}

// watch 在 conn 閒置時監看它。連線中斷代表鎖已經放開，其他執行個體可能接手，
// 這裡必須立刻停止。使用 conn 之前要先呼叫 stop。
func watch(ctx context.Context, conn *pgx.Conn, lost context.CancelFunc) (stop func()) {
	ctx, cancel := context.WithCancel(ctx)
	done := make(chan struct{})
	go func() {
		defer close(done)
		for {
			if _, err := conn.WaitForNotification(ctx); ctx.Err() != nil {
				return
			} else if err != nil {
				lost()
				return
			}
		}
	}()
	return func() { cancel(); <-done }
}

func (s *Service) execute(parent context.Context, repo *resticRepo, run *dbq.ResticBackupRun, conn *pgx.Conn) error {
	ctx, lost := context.WithCancel(parent)
	defer lost()
	q, now := s.queries(), s.d.NowMS()
	if err := q.BackupRunStarted(ctx, dbq.BackupRunStartedParams{Now: &now, ID: run.ID}); err != nil {
		return err
	}
	saved, err := s.snapshot(ctx, repo, run, conn, func() (stop func()) { return watch(ctx, conn, lost) })
	// 之後不再用到 conn，一直監看到結果寫完。
	defer watch(ctx, conn, lost)()
	if ctx.Err() != nil {
		return nil // 保持「執行中」，下一輪或其他執行個體會接續
	}
	if err != nil {
		if err := s.fail(ctx, q, run.ID, err); err != nil {
			return err
		}
		s.maintain(ctx, repo, run.ID, false)
		return nil
	}
	now = s.d.NowMS()
	recorded, err := q.BackupRunSucceeded(ctx, dbq.BackupRunSucceededParams{Now: &now, SnapshotID: &saved.id, KnownGaps: saved.knownGaps, ID: run.ID})
	if err != nil {
		return err
	}
	if recorded == 0 {
		s.d.Log.Warn("找不到這次備份的執行紀錄", "event", "restic_backup_record_missing", "runId", run.ID, "snapshotId", saved.id)
		return nil
	}
	s.d.Log.Info("Restic 備份完成", "event", "restic_backup_succeeded", "runId", run.ID, "snapshotId", saved.id, "knownGaps", saved.knownGaps)
	s.maintain(ctx, repo, run.ID, true)
	return nil
}

const stagePrefix = "assetpilot-restic-"

// clearFinished 清掉已經結束的備份留下的暫存資料夾。備份被強制結束、之後又記為失敗時，不會有人再清它，
// 裡面可能有還沒上鎖的設定。只清這個資料庫查得到結果的，同一台主機的其他網站可能正在備份。
func (s *Service) clearFinished(ctx context.Context) {
	found, err := filepath.Glob(filepath.Join(os.TempDir(), stagePrefix+"*"))
	var ids []string
	for _, folder := range found {
		if id := strings.TrimPrefix(filepath.Base(folder), stagePrefix); runID.MatchString(id) {
			ids = append(ids, id)
		}
	}
	if err == nil && len(ids) > 0 {
		var finished map[string]runRecord
		finished, err = finishedRuns(ctx, s.queries(), ids)
		for id := range finished {
			err = errors.Join(err, os.RemoveAll(filepath.Join(os.TempDir(), stagePrefix+id)))
		}
	}
	if err != nil && ctx.Err() == nil {
		s.d.Log.Warn("無法清除以前備份的暫存資料夾", "event", "restic_staging_cleanup_failed", "err", err)
	}
}

// snapshot 對應 createSnapshot。上次中斷前已經驗證過的快照直接沿用。
func (s *Service) snapshot(ctx context.Context, repo *resticRepo, run *dbq.ResticBackupRun, conn *pgx.Conn, watch func() (stop func())) (*savedSnapshot, error) {
	if !runID.MatchString(run.ID) { // 會用在資料夾名稱
		return nil, resticError("backup_failed")
	}
	s.clearFinished(ctx)
	stage := filepath.Join(os.TempDir(), stagePrefix+run.ID)
	stop := watch()
	saved, err := repo.recover(ctx, run.ID)
	if err == nil {
		// 持有鎖才走到這裡，留下來的一定是同一次備份中斷的內容。
		err = os.RemoveAll(stage)
	}
	if err == nil && saved == nil && run.Status == "running" {
		err = repo.discardInterrupted(ctx, run.ID)
	}
	stop()
	if err != nil || saved != nil {
		return saved, err
	}
	defer func() {
		if err := os.RemoveAll(stage); err != nil {
			s.d.Log.Warn("無法清除備份的暫存資料夾", "event", "restic_staging_cleanup_failed", "err", err)
		}
	}()
	var manifest []byte
	for attempt := 1; ; attempt++ {
		if err := errors.Join(os.RemoveAll(stage), os.Mkdir(stage, 0o700)); err != nil {
			return nil, err
		}
		manifest, err = s.capture(ctx, conn, watch, stage, run.ID)
		if !errors.Is(err, errAttachmentMoved) {
			break
		}
		if attempt == 2 {
			return nil, resticError("attachment_size_changed")
		}
		s.d.Log.Info("附件在備份途中改變，重新開始備份", "event", "restic_backup_restarted", "runId", run.ID)
	}
	if err != nil {
		return nil, err
	}
	defer watch()()
	return repo.upload(ctx, run.ID, stage, manifest)
}

// maintain 對應 maintainAfterRun：清理過期的快照，每週檢查一次備份庫。失敗只記在執行紀錄。
func (s *Service) maintain(ctx context.Context, repo *resticRepo, id string, succeeded bool) {
	q := s.queries()
	err := func() error {
		row, err := q.BackupResticSettings(ctx)
		if err != nil {
			return err
		}
		if succeeded {
			if err := repo.retain(ctx, settingsOf(row), func(ids []string) (map[string]runRecord, error) { return finishedRuns(ctx, q, ids) }); err != nil {
				return err
			}
		}
		if s.d.NowMS()-row.LastPrunedAt < pruneEvery.Milliseconds() {
			return nil
		}
		if err := repo.prune(ctx, row.RetentionDays, s.d.Now()); err != nil {
			return err
		}
		return q.BackupResticPruned(ctx, s.d.NowMS())
	}()
	if err == nil || ctx.Err() != nil {
		return
	}
	s.d.Log.Warn("Restic 備份庫維護失敗", "event", "restic_maintenance_failed", "runId", id, "err", err)
	if err := q.BackupMaintenanceFailed(ctx, id); err != nil {
		s.d.Log.Warn("無法記錄備份庫維護失敗", "runId", id, "err", err)
	}
}

func finishedRuns(ctx context.Context, q *dbq.Queries, ids []string) (map[string]runRecord, error) {
	rows, err := q.BackupFinishedRuns(ctx, ids)
	if err != nil {
		return nil, err
	}
	records := make(map[string]runRecord, len(rows))
	for _, r := range rows {
		record := runRecord{status: r.Status}
		if r.SnapshotID != nil {
			record.snapshotID = *r.SnapshotID
		}
		records[r.ID] = record
	}
	return records, nil
}
