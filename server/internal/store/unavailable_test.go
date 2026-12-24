package store

import (
	"context"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net"
	"os"
	"slices"
	"testing"
	"testing/synctest"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
)

func TestIsUnavailable(t *testing.T) {
	refused := &net.OpError{Op: "dial", Err: errors.New("connection refused")}
	for _, c := range []struct {
		name string
		err  error
		want bool
	}{
		{"沒有錯誤", nil, false},
		{"指定的錯誤", fmt.Errorf("查詢: %w", ErrUnavailable), true},
		{"伺服器關機", &pgconn.PgError{Code: "57P01"}, true},
		{"伺服器啟動中", &pgconn.PgError{Code: "57P03"}, true},
		{"連線數已滿", &pgconn.PgError{Code: "53300"}, true},
		{"連線例外", &pgconn.PgError{Code: "08006"}, true},
		{"連線已關閉", fmt.Errorf("commit: %w", pgconn.ErrConnClosed), true},
		{"等不到連線", errAcquireTimeout, true},
		{"讀取時斷線", markLost(io.EOF), true},
		{"寫入時斷線", markLost(refused), true},
		{"唯一限制", &pgconn.PgError{Code: "23505"}, false},
		{"檢查限制", &pgconn.PgError{Code: "23514"}, false},
		{"語法錯誤", &pgconn.PgError{Code: "42601"}, false},
		{"死結", &pgconn.PgError{Code: "40P01"}, false},
		{"查詢被取消", &pgconn.PgError{Code: "57014"}, false},
		{"查無資料", pgx.ErrNoRows, false},
		{"使用者取消", fmt.Errorf("查詢: %w", context.Canceled), false},
		{"使用者取消時連線也斷了", errors.Join(context.Canceled, ErrUnavailable), false},
		{"請求到期", context.DeadlineExceeded, false},
		{"取消造成的讀取逾時", markLost(os.ErrDeadlineExceeded), false},
		{"其他網路服務連不上", refused, false},
		{"請求內容不完整", io.ErrUnexpectedEOF, false},
	} {
		if got := IsUnavailable(c.err); got != c.want {
			t.Errorf("%s 得到 %v", c.name, got)
		}
	}
}

// 重試間隔對應 lib/db.ts：1 秒起，每次加倍，最長 30 秒。
func TestRetryDelays(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		start := time.Now()
		var at []int
		retry(t.Context(), func(context.Context) error {
			at = append(at, int(time.Since(start)/time.Second))
			if len(at) == 8 {
				return nil
			}
			return ErrUnavailable
		}, slog.New(slog.DiscardHandler))
		if want := []int{1, 3, 7, 15, 31, 61, 91, 121}; !slices.Equal(at, want) {
			t.Errorf("在第 %v 秒重試，應為 %v", at, want)
		}
	})
}

func TestRetryStops(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		ctx, cancel := context.WithTimeout(t.Context(), 10*time.Second)
		defer cancel()
		retry(ctx, func(context.Context) error { return ErrUnavailable }, slog.New(slog.DiscardHandler))
		calls := 0
		retry(t.Context(), func(context.Context) error { calls++; return errors.New("closed pool") }, slog.New(slog.DiscardHandler))
		if calls != 1 {
			t.Errorf("連線池關閉後仍重試 %d 次", calls)
		}
	})
}
