package store

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/es94111/AssetPilot/server/internal/config"
)

const (
	connectTimeout = 5 * time.Second
	retryFirst     = time.Second
	retryMax       = 30 * time.Second
)

// Connect 依環境變數建立正式程式用的連線池。
//
// 沒有設定或格式錯誤會回傳錯誤。資料庫暫時連不上則照常回傳 Store，並在背景重試到
// 連上或 ctx 取消為止；期間的查詢都會得到 IsUnavailable 的錯誤，恢復後不必重啟。
func Connect(ctx context.Context, env config.Env, log *slog.Logger) (*Store, error) {
	raw := env.Get("DATABASE_URL")
	if strings.TrimSpace(raw) == "" {
		return nil, errors.New("未設定 DATABASE_URL，AssetPilot 現在僅支援 PostgreSQL")
	}
	timeout := connectTimeout
	if ms := positiveInt(env.Get("POSTGRES_CONNECTION_TIMEOUT_MS")); ms > 0 {
		timeout = time.Duration(ms) * time.Millisecond
	}
	s, err := open(ctx, raw, env, positiveInt(env.Get("DATABASE_POOL_MAX")), timeout)
	if err != nil {
		return nil, fmt.Errorf("DATABASE_URL: %w", err)
	}
	err = s.Pool.Ping(ctx)
	switch {
	case err == nil:
		log.Info("資料庫已連線")
	case ctx.Err() != nil:
		s.Pool.Close()
		return nil, ctx.Err()
	default:
		log.Warn("資料庫連不上，會在背景重試", "err", connectReason(err))
		go retry(ctx, s.Pool.Ping, log)
	}
	return s, nil
}

// retry 對應 scheduleInitializationRetry。
func retry(ctx context.Context, ping func(context.Context) error, log *slog.Logger) {
	for delay := retryFirst; ; delay = min(delay*2, retryMax) {
		select {
		case <-ctx.Done():
			return
		case <-time.After(delay):
		}
		err := ping(ctx)
		if err == nil {
			log.Info("資料庫已恢復連線")
			return
		}
		if !IsUnavailable(err) {
			return // 連線池已關閉，或伺服器正在停止
		}
		log.Warn("資料庫仍連不上", "err", connectReason(err))
	}
}

// connectReason 去掉 pgx 加上的帳號與資料庫名稱，只留下原因。
func connectReason(err error) error {
	if cause := errors.Unwrap(err); cause != nil {
		return cause
	}
	return err
}

// OpenDirect 用 DIRECT_URL 建立一條不經過連線池代理的專用連線，給備份和長時間持有的
// 鎖使用。沒有設定就退回 DATABASE_URL，對應 buildPgMaintenanceConfig。
//
// 呼叫端負責 Close。退回的 DATABASE_URL 可能仍是交易型代理，需要工作階段鎖或匯出快照時
// 要先用 IsTransactionPooler 檢查 conn.Config() 的 Host 和 Port。
func OpenDirect(ctx context.Context, env config.Env) (*pgx.Conn, error) {
	name, raw := maintenanceURL(env)
	if strings.TrimSpace(raw) == "" {
		return nil, errors.New("未設定 DATABASE_URL，AssetPilot 現在僅支援 PostgreSQL")
	}
	cfg, err := poolConfig(raw, env, connectTimeout) // Node 的維護連線固定等 5 秒
	if err != nil {
		return nil, fmt.Errorf("%s: %w", name, err)
	}
	cfg.ConnConfig.Tracer = nil
	return pgx.ConnectConfig(ctx, cfg.ConnConfig)
}

// maintenanceURL 對應 resolveMaintenanceConnectionString。
func maintenanceURL(env config.Env) (name, raw string) {
	if direct := strings.TrimSpace(env.Get("DIRECT_URL")); direct != "" {
		return "DIRECT_URL", direct
	}
	return "DATABASE_URL", env.Get("DATABASE_URL")
}

func open(ctx context.Context, raw string, env config.Env, maxConns int32, timeout time.Duration) (*Store, error) {
	cfg, err := poolConfig(raw, env, timeout)
	if err != nil {
		return nil, err
	}
	cfg.MaxConns = 10 // node-postgres 的預設值，Node 對交易型代理明訂的上限也是 10
	if maxConns > 0 {
		cfg.MaxConns = maxConns
	}
	pool, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		return nil, err
	}
	return &Store{Pool: pool}, nil
}

func poolConfig(raw string, env config.Env, timeout time.Duration) (*pgxpool.Config, error) {
	dsn, txPooler, err := normalizeURL(raw, env)
	if err != nil {
		return nil, err
	}
	// node-postgres 只用連線字串指定的憑證檔，pgx 還會讀 PGSSLROOTCERT 和家目錄。
	params := connParams(dsn)
	for _, name := range []string{"sslrootcert", "sslcert", "sslkey"} {
		if params[name] == "" {
			dsn += "&" + name + "="
		}
	}
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		return nil, errors.New("連線字串格式錯誤，或讀不到指定的憑證檔")
	}
	cfg.MaxConnIdleTime = 10 * time.Second  // 讓 Railway 閒置時能休眠
	cfg.HealthCheckPeriod = 5 * time.Second // 預設一分鐘才檢查一次，閒置連線會留太久
	conn := cfg.ConnConfig
	conn.ConnectTimeout = timeout
	// 和 node-postgres 一樣在連線時指定，否則資料庫設定成別的編碼時，中文會存成亂碼或無法讀寫。
	// 這是連線池代理都認得的啟動參數，其他設定不能放在這裡。
	conn.RuntimeParams["client_encoding"] = "UTF8"
	conn.BuildFrontend = markedFrontend
	conn.Tracer = acquireLimit{timeout}
	if txPooler {
		// Supabase 的 6543 埠不保留 prepared statement。
		conn.DefaultQueryExecMode = pgx.QueryExecModeExec
	}
	// 連線字串自己指定 sslrootcert 時，和 Node 一樣只信任那個檔案。
	if t := conn.TLSConfig; t != nil && t.RootCAs == nil && !t.InsecureSkipVerify {
		t.RootCAs, _ = config.ExtraCAs(env)
	}
	return cfg, nil
}
