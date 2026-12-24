package keyrotation

import (
	"errors"
	"net"
	"slices"
	"syscall"
	"time"

	"github.com/jackc/pgx/v5/pgconn"

	"github.com/es94111/AssetPilot/server/internal/store"
)

// 對應 lib/keyringRotationScheduleCore.ts 的常數。
const (
	HeartbeatInterval = 30 * time.Second
	TickInterval      = 30 * time.Second

	heartbeatTTL    = 120 * time.Second
	readinessGrace  = 120 * time.Second
	protocolVersion = 1
	day             = 24 * time.Hour
	maxDays         = 3650
	maxInstances    = 100
)

// retryDelays 是第 1 到第 3 次重試前的等待時間，之後就暫停。
var retryDelays = []time.Duration{time.Minute, 5 * time.Minute, 15 * time.Minute}

// readiness 對應 RotationReadinessSummary。
type readiness struct {
	Expected int64 `json:"expectedCount"`
	Observed int64 `json:"observedCount"`
	Ready    int64 `json:"readyCount"`
	Pending  int64 `json:"pendingCount"`
	Failed   int64 `json:"failedCount"`
}

// satisfied 對應 isRotationReadinessSatisfied：看得到的執行個體夠多，而且每一個都準備好。
func (r readiness) satisfied() bool {
	return r.Expected > 0 && r.Observed >= r.Expected && r.Ready == r.Observed && r.Pending == 0 && r.Failed == 0
}

// 連線中斷、死結、資料庫重啟等過一會兒可能就好的錯誤，對應 TRANSIENT_ERROR_CODES。
var transientCodes = []string{
	"08000", "08001", "08003", "08006", "08007", "08P01",
	"40001", "40P01", "53300", "53400", "57P01", "57P02", "57P03",
}

// transient 對應 isTransientRotationError，回答過一會兒重試有沒有機會成功。
func transient(err error) bool {
	var known *Error
	if errors.As(err, &known) {
		return known.Code == "ROTATION_BATCH_FAILED" && known.Cause != nil && transient(known.Cause)
	}
	var pg *pgconn.PgError
	if errors.As(err, &pg) {
		return slices.Contains(transientCodes, pg.Code)
	}
	var dns *net.DNSError
	return store.IsUnavailable(err) || errors.As(err, &dns) && dns.IsTemporary ||
		errors.Is(err, syscall.ECONNRESET) || errors.Is(err, syscall.ECONNREFUSED) ||
		errors.Is(err, syscall.ETIMEDOUT) || errors.Is(err, syscall.EPIPE)
}
