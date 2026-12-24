package adminusers

import (
	"errors"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/testdb"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

var now = time.Date(2026, 12, 11, 0, 0, 0, 0, time.UTC)

func daysAgo(days int) string { return usertime.ISO(now.AddDate(0, 0, -days)) }

func TestAuditRetentionCutoff(t *testing.T) {
	for raw, want := range map[string]Retention{
		"": {"90", new(daysAgo(90))}, "30": {"30", new(daysAgo(30))}, " 180 ": {"180", new(daysAgo(180))},
		"365": {"365", new(daysAgo(365))}, "forever": {"forever", nil},
	} {
		got, err := AuditRetentionCutoff(&raw, now)
		if err != nil || got.Value != want.Value || (got.Cutoff == nil) != (want.Cutoff == nil) ||
			got.Cutoff != nil && *got.Cutoff != *want.Cutoff {
			t.Errorf("%q 得到 %+v（%v）", raw, got, err)
		}
	}
	if got, err := AuditRetentionCutoff(nil, now); err != nil || got.Value != "90" {
		t.Errorf("NULL 得到 %+v（%v）", got, err)
	}
	for _, raw := range []string{"7", "garbage", "0", "Forever", " "} {
		if _, err := AuditRetentionCutoff(&raw, now); !errors.Is(err, ErrInvalidRetention) {
			t.Errorf("%q 應該無效，得到 %v", raw, err)
		}
	}
}

func TestPurgeExpiredAudit(t *testing.T) {
	s := testdb.New(t)
	for id, at := range map[string]string{
		"ancient": daysAgo(3650), "over": usertime.ISO(now.AddDate(0, 0, -30).Add(-time.Millisecond)),
		"exact": daysAgo(30), "fresh": usertime.ISO(now),
	} {
		testdb.Exec(t, s, `INSERT INTO data_operation_audit_log (id, user_id, role, action, "timestamp", result) VALUES ($1, 'u', 'user', 'x', $2, 'success')`, id, at)
	}
	purge := func(setting string) (out Purged, err error) {
		testdb.Exec(t, s, `UPDATE system_settings SET audit_log_retention_days = $1`, setting)
		err = s.InTx(t.Context(), func(tx pgx.Tx) error {
			var err error
			out, err = PurgeExpiredAudit(t.Context(), tx, now)
			return err
		})
		return out, err
	}
	left := func() string {
		return testdb.One[string](t, s, "SELECT string_agg(id, ',' ORDER BY id) FROM data_operation_audit_log")
	}
	if _, err := purge("7"); !errors.Is(err, ErrInvalidRetention) || left() != "ancient,exact,fresh,over" {
		t.Fatalf("設定無效時不能刪除：%v，剩下 %s", err, left())
	}
	if out, err := purge("forever"); err != nil || out.Deleted != 0 || out.Retention.Cutoff != nil || left() != "ancient,exact,fresh,over" {
		t.Fatalf("永久保留時不能刪除：%+v（%v），剩下 %s", out, err, left())
	}
	if out, err := purge("30"); err != nil || out.Deleted != 2 || left() != "exact,fresh" {
		t.Fatalf("保留 30 天得到 %+v（%v），剩下 %s", out, err, left())
	}
}
