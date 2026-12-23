// Package keyrotation 輪替用途金鑰：產生新金鑰、確認每個執行個體都讀得到、啟用，再分批重新加密。
// 對應 lib/keyringRotation.ts、keyringRotationScheduleCore.ts、keyringRotationScheduler.ts 與 keyMigration.ts。
//
// 狀態都在資料庫，和 Node 用相同的資料表、鎖與欄位，任何一邊開始的輪替另一邊都能接著做。
//
//	s := keyrotation.From(d)
//	s.Heartbeat(ctx) // 每個執行個體每 HeartbeatInterval 一次，不管輪替由誰執行
//	s.Tick(ctx)      // 只有 ASSETPILOT_GO_JOBS 列出 keyring 時，每 TickInterval 一次
//
// # 為什麼不會遺失資料
//
// 啟用新金鑰時舊金鑰變成 previous，仍然讀得到，而且程式從不刪除它。所以重新加密做到一半停下來，
// 新舊兩種密文都解得開。每一批的密文與進度在同一個交易寫入，只有內容和讀到的完全相同才會換掉。
//
// # 過渡期不啟用新金鑰
//
// 設定了 LEGACY_URL 代表後面還有 Node。輪替由 Node 執行時，Node 和 Go 各自回報心跳，兩邊都讀得到才會啟用，
// 和平常一樣。Node 把 keyring 交給 Go 之後就不再回報，Go 無法得知它讀不讀得到，所以這時不建立也不啟用
// 新金鑰，並替它回報還沒準備好。已經啟用、正在重新加密的輪替可以繼續，因為啟用時已經確認過。
package keyrotation

import (
	"context"
	"errors"
	"regexp"
	"sync"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

const (
	// operationsLock 和 Node 的 KEYRING_ROTATION_LOCK_NAME 相同，新增照片金鑰時也用這一把。
	operationsLock = "assetpilot:keyring:rotation-operations"
	settingsLock   = "assetpilot:keyring:rotation-settings"
	batchSize      = 100
)

// 輪替的狀態，存在 keyring_rotations.status。
const (
	prepared   = "prepared"
	running    = "running"
	paused     = "paused"
	completed  = "completed"
	rolledBack = "rolled_back"
)

// Service 整個程式共用一份，用 From 取得。
type Service struct {
	d *core.Deps
	// queries 平常是 dbq.New，測試的對照組用它拿掉保護條件。
	queries func(dbq.DBTX) *dbq.Queries
	// instance 是這個執行個體的識別碼與啟動時間，第一次回報心跳時才產生。
	instance func() instance
	warnOnce sync.Once
}

type instance struct {
	id      string
	started int64
}

func From(d *core.Deps) *Service { return core.Shared(d, New) }

func New(d *core.Deps) *Service {
	return &Service{
		d: d, queries: dbq.New,
		instance: sync.OnceValue(func() instance { return instance{ids.UUID(), d.NowMS()} }),
	}
}

func (s *Service) pool() *dbq.Queries { return s.queries(s.d.Store.Pool) }

// silentNode 回答後面是不是還有不回報心跳的 Node。見套件註解。
func (s *Service) silentNode() bool {
	return textx.Trim(s.d.Env.Get("LEGACY_URL")) != "" && config.GoRuns(s.d.Env, config.JobKeyring)
}

// Error 對應 KeyRotationError。Message 會直接顯示給管理員，不含任何金鑰內容。
type Error struct {
	Code    string
	Message string
	Cause   error
}

func (e *Error) Error() string { return e.Message }
func (e *Error) Unwrap() error { return e.Cause }

func fail(code, message string) error { return &Error{Code: code, Message: message} }

func hasCode(err error, codes ...string) bool {
	var e *Error
	if !errors.As(err, &e) {
		return false
	}
	for _, code := range codes {
		if e.Code == code {
			return true
		}
	}
	return false
}

var safeCode = regexp.MustCompile(`^[A-Za-z0-9_-]{1,64}$`)

// sourceCode 對應 error.code，只認得資料庫的錯誤代碼。
func sourceCode(err error) string {
	var pg *pgconn.PgError
	switch {
	case errors.As(err, &pg) && safeCode.MatchString(pg.Code):
		return pg.Code
	case store.IsUnavailable(err):
		return "DATABASE_UNAVAILABLE"
	}
	return ""
}

// errorCode 對應排程器的 errorCode，結果會存進資料庫並顯示給管理員。
func errorCode(err error) string {
	var e *Error
	if errors.As(err, &e) {
		return e.Code
	}
	if code := sourceCode(err); code != "" {
		return code
	}
	return "ROTATION_RUN_FAILED"
}

// exclusive 在鎖裡執行 fn，拿不到就回傳 ROTATION_BUSY，不等待。
func (s *Service) exclusive(ctx context.Context, name string, busy string, fn func(*dbq.Queries) error) error {
	return s.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		q := s.queries(tx)
		if ok, err := q.RotationTryLock(ctx, name); err != nil {
			return err
		} else if !ok {
			return fail("ROTATION_BUSY", busy)
		}
		return fn(q)
	})
}

const (
	busyRotation = "同用途已有金鑰輪換工作正在執行"
	busySettings = "Another key-rotation operation is in progress"
	lockWait     = 5 * time.Second
)

// queued 和 exclusive 相同，但會等一下。
//
// Node 拿不到鎖就直接失敗，因為同一個程式裡不會有另一批正在寫入。Go 會，管理員剛好在
// 兩批之間按下暫停時不能因此失敗。
func (s *Service) queued(ctx context.Context, name string, fn func(*dbq.Queries) error) error {
	err := s.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		if _, err := tx.Exec(ctx, "SELECT set_config('lock_timeout', $1, true)", lockWait.String()); err != nil {
			return err
		}
		q := s.queries(tx)
		if err := q.RotationLock(ctx, name); err != nil {
			return err
		}
		return fn(q)
	})
	var pg *pgconn.PgError
	if errors.As(err, &pg) && pg.Code == "55P03" { // lock_not_available
		return fail("ROTATION_BUSY", busySettings)
	}
	return err
}

// minter 由 keyring.DB 實作。測試用的 keyring.Static 不能輪替。
type minter interface {
	NewPending(context.Context, keyring.Purpose) (dbq.KeyringInsertKeyParams, error)
}

func supported(purpose string) bool {
	return purpose == string(keyring.PurposeJWT) || purpose == string(keyring.PurposeAPIToken) || purpose == string(keyring.PurposePhoto)
}

func missing(err error) bool { return errors.Is(err, pgx.ErrNoRows) }
