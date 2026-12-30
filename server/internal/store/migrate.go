package store

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/stdlib"
	"github.com/pressly/goose/v3"

	"github.com/es94111/AssetPilot/server/db"
	"github.com/es94111/AssetPilot/server/internal/config"
)

// versionTable 記錄資料表升級到第幾版，由 goose 管理。
//
// 名稱以 assetpilot_migration_ 開頭，Node 與 Go 的備份都會略過這種資料表：版本屬於這個資料庫，
// 不屬於資料，還原備份時不能被換掉。
const versionTable = "assetpilot_migration_versions"

// Migrate 建立資料表並登記版本。只有後面沒有 Node 時才呼叫（見 config.NodeBehind），過渡期由 Node 負責。
//
// 空的資料庫會建立完整的結構與預設資料。已經有資料表的，結構相符才登記為第 1 版；
// 不符就回傳 *SchemaError，什麼都不改。好幾個程式同時啟動時一個一個來，只有第一個會建立。
func (s *Store) Migrate(ctx context.Context, env config.Env) error {
	conn, err := OpenDirect(ctx, env)
	if err != nil {
		return err
	}
	defer func() {
		ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), 5*time.Second)
		defer cancel()
		_ = conn.Close(ctx) // 同時放開下面的鎖
	}()
	// 鎖放在交易裡，經過交易型的連線池代理時也有效。
	lock, err := conn.Begin(ctx)
	if err != nil {
		return err
	}
	for _, sql := range []string{
		"SET LOCAL idle_in_transaction_session_timeout = 0",
		"SELECT pg_advisory_xact_lock(hashtextextended('assetpilot:schema', 0))",
	} {
		if _, err := lock.Exec(ctx, sql); err != nil {
			return err
		}
	}

	registered, err := versionRegistered(ctx, lock)
	if err != nil {
		return err
	}
	if !registered {
		found, err := hasTables(ctx, lock)
		if err != nil {
			return err
		}
		if found { // 動手之前先確認，不符時連版本紀錄都不留
			// 在回滾的子交易預演後來的升級，先核對其餘舊結構。
			preview, err := lock.Begin(ctx)
			if err != nil {
				return err
			}
			for _, sql := range db.Upgrades {
				if _, err = preview.Exec(ctx, sql); err != nil {
					return err
				}
			}
			err = VerifySchemaIn(ctx, preview)
			if rollbackErr := preview.Rollback(ctx); rollbackErr != nil {
				return rollbackErr
			}
			if err != nil {
				return err
			}
		}
	}

	pool := stdlib.OpenDB(*conn.Config())
	defer func() { _ = pool.Close() }()
	migrations := []*goose.Migration{goose.NewGoMigration(1, &goose.GoFunc{RunTx: baseline}, nil)}
	for i, upgrade := range db.Upgrades {
		migrations = append(migrations, goose.NewGoMigration(int64(i+2), &goose.GoFunc{RunTx: func(ctx context.Context, tx *sql.Tx) error {
			_, err := tx.ExecContext(ctx, upgrade)
			return err
		}}, nil))
	}
	provider, err := goose.NewProvider(goose.DialectPostgres, pool, nil,
		goose.WithTableName(versionTable), goose.WithDisableGlobalRegistry(true), goose.WithSlog(slog.New(slog.NewTextHandler(io.Discard, nil))),
		goose.WithGoMigrations(migrations...))
	if err != nil {
		return err
	}
	if _, err := provider.Up(ctx); err != nil {
		var partial *goose.PartialError
		if errors.As(err, &partial) {
			err = partial.Err
		}
		return fmt.Errorf("建立資料表: %w", err)
	}
	// 版本紀錄不在備份裡。退回上一版、還原升級前的備份再升級時，紀錄說做過了，欄位卻不在，所以再補一次。
	var missing *SchemaError
	if err := VerifySchemaIn(ctx, lock); !errors.As(err, &missing) {
		return err
	}
	return s.InTx(ctx, func(tx pgx.Tx) error { return ApplyUpgrades(ctx, tx) })
}

func versionRegistered(ctx context.Context, tx pgx.Tx) (registered bool, err error) {
	var exists bool
	if err := tx.QueryRow(ctx, "SELECT to_regclass($1) IS NOT NULL", "public."+versionTable).Scan(&exists); err != nil || !exists {
		return false, err
	}
	err = tx.QueryRow(ctx, "SELECT EXISTS (SELECT 1 FROM public."+versionTable+" WHERE version_id = 1 AND is_applied)").Scan(&registered)
	return registered, err
}

const tableCount = "SELECT count(*) FROM information_schema.tables WHERE table_schema = 'public' AND table_name IN ('users', 'transactions', 'accounts')"

// hasTables 判斷這是不是 AssetPilot 的資料庫。部署者自己放的其他資料表不算。
func hasTables(ctx context.Context, tx pgx.Tx) (bool, error) {
	var n int
	err := tx.QueryRow(ctx, tableCount).Scan(&n)
	return n > 0, err
}

// baseline 是第 1 版，內容等於 v6 過橋版建立的結構。已經有資料表時不用做事，Migrate 已經核對過。
// 整段在同一個交易裡，中途失敗不會留下一半的資料表。
func baseline(ctx context.Context, tx *sql.Tx) error {
	var n int
	if err := tx.QueryRowContext(ctx, tableCount).Scan(&n); err != nil || n > 0 {
		return err
	}
	_, err := tx.ExecContext(ctx, baselineSQL())
	return err
}

// baselineSQL 去掉 pg_dump 開頭的連線設定。它們會留在連線上影響後面的查詢，
// 而且 transaction_timeout 只有 PostgreSQL 17 以後才認得。
func baselineSQL() string {
	var b strings.Builder
	b.WriteString("SET LOCAL check_function_bodies = false;\n")
	for line := range strings.Lines(db.Schema) {
		if !strings.HasPrefix(line, "SET ") && !strings.HasPrefix(line, "SELECT pg_catalog.set_config(") {
			b.WriteString(line)
		}
	}
	b.WriteString(db.Seed)
	return b.String()
}
