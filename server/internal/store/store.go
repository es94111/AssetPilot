// Package store 管連線池、交易與鎖。
package store

import (
	"context"
	"errors"
	"fmt"
	// nosemgrep: go.lang.security.audit.crypto.math_random.math-random-used -- 只用來錯開重試的等待時間，不產生金鑰或識別碼
	"math/rand/v2"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"
)

type Store struct{ Pool *pgxpool.Pool }

// ErrUnavailable 表示資料庫目前連不上，HTTP 層會回 503 DATABASE_UNAVAILABLE。
var ErrUnavailable = errors.New("資料庫目前無法連線")

func Open(ctx context.Context, rawURL string, maxConns int32) (*Store, error) {
	return OpenTimeout(ctx, rawURL, maxConns, 5*time.Second)
}

// OpenTimeout 可以指定建立連線的期限。正式程式用 Open，較慢的測試庫才放寬。
func OpenTimeout(ctx context.Context, rawURL string, maxConns int32, connectTimeout time.Duration) (*Store, error) {
	dsn, txPooler, err := NormalizeURL(rawURL)
	if err != nil {
		return nil, fmt.Errorf("DATABASE_URL 格式錯誤") // 不把連線字串印出來，裡面有密碼
	}
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		return nil, fmt.Errorf("DATABASE_URL 格式錯誤")
	}
	cfg.MaxConns = 10 // node-postgres 的預設值
	if maxConns > 0 {
		cfg.MaxConns = maxConns
	}
	cfg.MaxConnIdleTime = 10 * time.Second // 讓 Railway 閒置時能休眠
	cfg.ConnConfig.ConnectTimeout = connectTimeout
	if txPooler {
		// Supabase 的 6543 埠不保留 prepared statement。
		cfg.ConnConfig.DefaultQueryExecMode = pgx.QueryExecModeExec
	}
	pool, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		return nil, err
	}
	return &Store{Pool: pool}, nil
}

// InTx 在一個交易裡執行 fn；遇到死結或序列化失敗時整段重跑，最多 3 次。
// 因此 fn 內只能做資料庫工作，不能寄信、推播或呼叫外部 API。
func (s *Store) InTx(ctx context.Context, fn func(pgx.Tx) error) error {
	for attempt := 1; ; attempt++ {
		err := pgx.BeginFunc(ctx, s.Pool, fn)
		var pg *pgconn.PgError
		retry := errors.As(err, &pg) && (pg.Code == "40P01" || pg.Code == "40001")
		if !retry || attempt == 3 {
			return err
		}
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-time.After(time.Duration(20+rand.IntN(60)) * time.Millisecond):
		}
	}
}

// LockOwner 讓同一個資料擁有者（個人或共用帳本）的寫入排隊，交易結束自動放開。
// domain 例如 "transactions"、"stocks"、"expense-invoices"。
func LockOwner(ctx context.Context, tx pgx.Tx, domain, ownerID string) error {
	_, err := tx.Exec(ctx,
		`SELECT pg_advisory_xact_lock(hashtextextended($1, 0))`,
		"assetpilot:"+domain+":"+ownerID)
	return err
}

// IsUnique 判斷是否撞到唯一索引。一律看錯誤代碼，不比對錯誤文字。
func IsUnique(err error) bool {
	var pg *pgconn.PgError
	return errors.As(err, &pg) && pg.Code == "23505"
}
