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

	"github.com/es94111/AssetPilot/server/internal/config"
)

type Store struct{ Pool *pgxpool.Pool }

// Open 用指定的連線字串建立連線池，不會等到連上才回傳。正式程式用 Connect。
func Open(ctx context.Context, rawURL string, maxConns int32) (*Store, error) {
	return OpenTimeout(ctx, rawURL, maxConns, connectTimeout)
}

// OpenTimeout 可以指定建立連線與等待連線的期限，較慢的測試庫才放寬。
func OpenTimeout(ctx context.Context, rawURL string, maxConns int32, timeout time.Duration) (*Store, error) {
	s, err := open(ctx, rawURL, config.FromOS(), maxConns, timeout)
	if err != nil {
		return nil, fmt.Errorf("DATABASE_URL: %w", err)
	}
	return s, nil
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

// ReadSnapshot 對應 readPostgresSnapshot：fn 內的查詢都看到同一個時間點的資料，
// 而且不能寫入。
func (s *Store) ReadSnapshot(ctx context.Context, fn func(pgx.Tx) error) error {
	return pgx.BeginTxFunc(ctx, s.Pool, pgx.TxOptions{IsoLevel: pgx.RepeatableRead, AccessMode: pgx.ReadOnly}, fn)
}

// LockOwner 讓同一個資料擁有者（個人或共用帳本）的寫入排隊，交易結束自動放開。
// domain 例如 "transactions"、"stocks"、"expense-invoices"。
//
// 共用帳本已經刪除時回傳 ErrLedgerGone，見 HoldOwner。
func LockOwner(ctx context.Context, tx pgx.Tx, domain, ownerID string) error {
	_, err := tx.Exec(ctx,
		`SELECT pg_advisory_xact_lock(hashtextextended($1, 0))`,
		"assetpilot:"+domain+":"+ownerID)
	if err != nil {
		return err
	}
	return HoldOwner(ctx, tx, ownerID)
}

// ErrBusy 代表 LockBriefly 等不到鎖。
var ErrBusy = errors.New("資料正在由其他人寫入")

// LockBriefly 執行 lock，最多等半秒，等不到時回傳 ErrBusy，這個交易就不能再使用。
//
// 用在看畫面時順便做的工作。匯入與還原會拿著鎖好幾秒，只是看畫面的人不用等它。
func LockBriefly(ctx context.Context, tx pgx.Tx, lock func() error) error {
	if _, err := tx.Exec(ctx, "SET LOCAL lock_timeout = '500ms'"); err != nil {
		return err
	}
	if err := lock(); err != nil {
		var pg *pgconn.PgError
		if errors.As(err, &pg) && pg.Code == "55P03" {
			return ErrBusy
		}
		return err
	}
	_, err := tx.Exec(ctx, "SET LOCAL lock_timeout TO DEFAULT")
	return err
}

// BeforeBulkCommit 在大量寫入交易（transactions）之後、提交之前呼叫。
//
// 發票配對的觸發器在提交時對每一筆交易各執行一次，而 PostgreSQL 預設每次都重新規劃裡面的查詢，
// 時間幾乎都花在規劃上。這裡讓它們沿用同一份計畫。只影響這個交易剩下的部分，配對結果不變。
func BeforeBulkCommit(ctx context.Context, tx pgx.Tx) error {
	_, err := tx.Exec(ctx, "SET LOCAL plan_cache_mode = force_generic_plan")
	return err
}

// IsUnique 判斷是否撞到唯一索引。一律看錯誤代碼，不比對錯誤文字。
func IsUnique(err error) bool {
	var pg *pgconn.PgError
	return errors.As(err, &pg) && pg.Code == "23505"
}

// IsMissingParent 判斷外鍵指到的那一列是不是已經不在。
func IsMissingParent(err error) bool {
	var pg *pgconn.PgError
	return errors.As(err, &pg) && pg.Code == "23503"
}

// IsBadText 代表內容有資料庫存不下的字元，也就是空字元（網址的 %00、JSON 的 \u0000）。
func IsBadText(err error) bool {
	var pg *pgconn.PgError
	return errors.As(err, &pg) && pg.Code == "22021"
}
