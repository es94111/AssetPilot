package store

import (
	"context"
	"errors"
	"fmt"
	"io"
	"net"
	"os"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgproto3"
	"github.com/jackc/pgx/v5/pgxpool"
)

// ErrUnavailable 表示資料庫目前連不上，HTTP 層會回 503 DATABASE_UNAVAILABLE。
var ErrUnavailable = errors.New("資料庫目前無法連線")

// IsUnavailable 判斷錯誤是不是因為資料庫連不上、連線中斷，或等不到可用的連線。
//
// 只認得由資料庫連線產生的錯誤。抓股價之類的網路錯誤不算，使用者取消請求也不算。
func IsUnavailable(err error) bool {
	if err == nil || errors.Is(err, context.Canceled) {
		return false
	}
	var connect *pgconn.ConnectError
	if errors.Is(err, ErrUnavailable) || errors.Is(err, pgconn.ErrConnClosed) || errors.As(err, &connect) {
		return true
	}
	var pg *pgconn.PgError
	if !errors.As(err, &pg) {
		return false
	}
	switch pg.Code {
	case "57P01", "57P02", "57P03", "57P05", "53300": // 關機、當機、啟動中、閒置過久、連線數已滿
		return true
	}
	return strings.HasPrefix(pg.Code, "08")
}

// markLost 標記讀寫資料庫連線時發生的錯誤，才不會和其他網路錯誤混在一起。
func markLost(err error) error {
	switch {
	case err == nil, errors.Is(err, net.ErrClosed), errors.Is(err, os.ErrDeadlineExceeded):
		return err // 期限由 pgx 在請求取消時設定，不是斷線
	case errors.Is(err, io.EOF):
		err = io.ErrUnexpectedEOF
	}
	return fmt.Errorf("%w，連線中斷: %w", ErrUnavailable, err)
}

type lostReader struct{ io.Reader }

func (r lostReader) Read(p []byte) (int, error) {
	n, err := r.Reader.Read(p)
	return n, markLost(err)
}

type lostWriter struct{ io.Writer }

func (w lostWriter) Write(p []byte) (int, error) {
	n, err := w.Writer.Write(p)
	return n, markLost(err)
}

// markedFrontend 接在 TLS 之上，加密與否都看得到連線中斷。
func markedFrontend(r io.Reader, w io.Writer) *pgproto3.Frontend {
	return pgproto3.NewFrontend(lostReader{r}, lostWriter{w})
}

// acquireLimit 限制等待連線的時間，對應 pg-pool 的 connectionTimeoutMillis。
//
// pgxpool 只看呼叫端的 ctx，請求沒有期限就會一直等下去。放在 tracer 才能同時涵蓋
// InTx 和直接使用 Pool 的查詢。期限只管取得連線，不影響之後的查詢。
type acquireLimit struct{ timeout time.Duration }

func (l acquireLimit) TraceAcquireStart(ctx context.Context, _ *pgxpool.Pool, _ pgxpool.TraceAcquireStartData) context.Context {
	limited, cancel := context.WithTimeout(ctx, l.timeout)
	return acquireCtx{limited, ctx, cancel}
}

func (acquireLimit) TraceAcquireEnd(ctx context.Context, _ *pgxpool.Pool, _ pgxpool.TraceAcquireEndData) {
	if c, ok := ctx.(acquireCtx); ok {
		c.cancel()
	}
}

// pgx 要求 Tracer 必須實作 QueryTracer，這裡不記錄查詢。
func (acquireLimit) TraceQueryStart(ctx context.Context, _ *pgx.Conn, _ pgx.TraceQueryStartData) context.Context {
	return ctx
}
func (acquireLimit) TraceQueryEnd(context.Context, *pgx.Conn, pgx.TraceQueryEndData) {}

// acquireCtx 分得出是等太久，還是請求自己取消或到期。
type acquireCtx struct {
	context.Context
	request context.Context
	cancel  context.CancelFunc
}

func (c acquireCtx) Err() error {
	if err := c.request.Err(); err != nil {
		return err
	}
	if c.Context.Err() != nil {
		return errAcquireTimeout
	}
	return nil
}

var errAcquireTimeout = fmt.Errorf("%w，等待可用連線逾時", ErrUnavailable)
