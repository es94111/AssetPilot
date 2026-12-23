package adminusers

import (
	"context"
	"errors"
	"slices"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

const (
	defaultRetention = "90"
	forever          = "forever"
)

var retentionDays = map[string]int{"30": 30, "90": 90, "180": 180, "365": 365}

// ErrInvalidRetention 表示資料庫裡的保留天數不是合法值。這時一筆都不能刪。
var ErrInvalidRetention = errors.New("audit_log_retention_days 設定值無效")

// Retention 是解析後的保留設定。
type Retention struct {
	Value  string  // 30、90、180、365 或 forever
	Cutoff *string // 早於這個時間的紀錄已逾期。nil 代表永久保留，不刪任何紀錄
}

// AuditRetentionCutoff 對應 parseAuditRetention 與 auditRetentionCutoff。
// NULL 和空字串當成 90 天，其他不合法的值回傳 ErrInvalidRetention。
func AuditRetentionCutoff(raw *string, now time.Time) (Retention, error) {
	if raw == nil || *raw == "" {
		raw = new(defaultRetention)
	}
	value := jsin.Trim(*raw)
	if value == forever {
		return Retention{Value: value}, nil
	}
	days, ok := retentionDays[value]
	if !ok {
		return Retention{}, ErrInvalidRetention
	}
	// 每天固定 24 小時，不受日光節約影響。
	cutoff := usertime.ISO(now.Add(-time.Duration(days) * 24 * time.Hour))
	return Retention{Value: value, Cutoff: &cutoff}, nil
}

// Purged 是一次清除的結果。
type Purged struct {
	Deleted   int64
	Retention Retention
}

// PurgeExpiredAudit 對應 purgeExpiredAuditLogs：依 system_settings 的保留天數，
// 刪除逾期的 data_operation_audit_log。設定無效時回傳 ErrInvalidRetention，一筆都不刪。
//
// 手動清除與每天的自動清理都用這個。登入紀錄的保留期固定 90 天，不在這裡處理。
// 手動清除的稽核由呼叫端在交易完成後寫入。
func PurgeExpiredAudit(ctx context.Context, tx pgx.Tx, now time.Time) (Purged, error) {
	q := dbq.New(tx)
	raw, err := q.AdminLockAuditRetention(ctx)
	if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		return Purged{}, err
	}
	keep, err := AuditRetentionCutoff(raw, now)
	if err != nil || keep.Cutoff == nil {
		return Purged{Retention: keep}, err
	}
	deleted, err := q.AdminPurgeAudit(ctx, *keep.Cutoff)
	return Purged{Deleted: deleted, Retention: keep}, err
}

// validRetention 對應 AUDIT_RETENTION_VALUES。
func validRetention(value string) bool {
	return slices.Contains([]string{"30", "90", "180", "365", forever}, value)
}
