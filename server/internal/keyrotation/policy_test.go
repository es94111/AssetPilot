package keyrotation

import (
	"errors"
	"fmt"
	"net"
	"slices"
	"syscall"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgconn"

	"github.com/es94111/AssetPilot/server/internal/store"
)

// 對應 tests/lib/keyringRotationScheduleCore.test.ts。
func TestReadinessNeedsEveryReplica(t *testing.T) {
	for _, c := range []struct {
		in   readiness
		want bool
	}{
		{readiness{2, 2, 2, 0, 0}, true},
		{readiness{1, 2, 2, 0, 0}, true},
		{readiness{3, 2, 2, 0, 0}, false},
		{readiness{2, 2, 1, 0, 1}, false},
		{readiness{2, 2, 1, 1, 0}, false},
		{readiness{1, 2, 1, 1, 0}, false}, // 夠多了，但有一個還沒回報
		{readiness{0, 0, 0, 0, 0}, false},
	} {
		if c.in.satisfied() != c.want {
			t.Errorf("%+v 應為 %v", c.in, c.want)
		}
	}
}

func TestRetryPolicy(t *testing.T) {
	if !slices.Equal(retryDelays, []time.Duration{60 * time.Second, 300 * time.Second, 900 * time.Second}) {
		t.Errorf("重試間隔 %v", retryDelays)
	}
	batch := func(cause error) error { return &Error{Code: "ROTATION_BATCH_FAILED", Message: "x", Cause: cause} }
	reset := &net.OpError{Op: "read", Err: syscall.ECONNRESET}
	for name, c := range map[string]struct {
		err  error
		want bool
	}{
		"連線重設":       {reset, true},
		"批次失敗，原因是逾時": {batch(syscall.ETIMEDOUT), true},
		"批次失敗，原因不明":  {batch(errors.New("壞掉")), false},
		"別人正在做":      {fail("ROTATION_BUSY", ""), false},
		"設定錯誤":       {fail("INVALID_ROTATION_SETTINGS", ""), false},
		"死結":         {fmt.Errorf("x: %w", &pgconn.PgError{Code: "40P01"}), true},
		"違反限制":       {batch(&pgconn.PgError{Code: "23514"}), false},
		"資料庫離線":      {batch(store.ErrUnavailable), true},
	} {
		if transient(c.err) != c.want {
			t.Errorf("%s 應為 %v", name, c.want)
		}
	}
}

func TestSettingsBounds(t *testing.T) {
	for v, want := range map[any]bool{1.0: true, 3650.0: true, 0.0: false, 3651.0: false, 1.5: false, "2": false, true: false, -1.0: false} {
		if _, got := whole(v, maxDays); got != want {
			t.Errorf("%v 應為 %v", v, want)
		}
	}
	for purpose, want := range map[string]bool{"jwt": true, "api-token": true, "photo": true, "einvoice": false, "": false} {
		if supported(purpose) != want {
			t.Errorf("%q 應為 %v", purpose, want)
		}
	}
}
