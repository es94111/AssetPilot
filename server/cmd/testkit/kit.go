package main

import (
	"cmp"
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/userdefaults"
)

type kit struct {
	store *store.Store
	env   config.Env
	now   func() time.Time
}

// testUser 對應 E2ETestUser。
type testUser struct {
	ID          string `json:"id"`
	Email       string `json:"email"`
	DisplayName string `json:"displayName"`
	Token       string `json:"token"`
}

// createUser 對應 createE2ETestUser。
func (k *kit) createUser(ctx context.Context, displayName string) (*testUser, error) {
	u := &testUser{ID: "e2e_" + ids.New(), DisplayName: cmp.Or(displayName, "E2E Test User")}
	u.Email = u.ID + "@e2e.assetpilot.test"
	now := k.now()
	s, err := k.newSession(ctx, u.ID, now)
	if err != nil {
		return nil, err
	}
	u.Token = s.Token
	return u, k.store.InTx(ctx, func(tx pgx.Tx) error {
		if _, err := tx.Exec(ctx, `INSERT INTO users (id, email, password_hash, display_name, created_at) VALUES ($1,$2,'e2e-no-password-login',$3,$4)`,
			u.ID, u.Email, u.DisplayName, now.UTC().Format("2006-01-02T15:04:05.000Z")); err != nil {
			return err
		}
		if err := userdefaults.Create(ctx, tx, u.ID, now); err != nil {
			return err
		}
		return s.save(ctx, tx)
	})
}

type session struct {
	Token string `json:"token"`

	id, userID   string
	now, expires int64
}

func (k *kit) newSession(ctx context.Context, userID string, now time.Time) (*session, error) {
	keys, err := k.signingKey(ctx)
	if err != nil {
		return nil, err
	}
	ttl, err := config.ParseJSDuration(cmp.Or(k.env.Get("JWT_EXPIRES"), "7d"))
	if err != nil {
		return nil, fmt.Errorf("JWT_EXPIRES: %w", err)
	}
	// 期限和 getTokenExpiresAt 相同：以憑證裡的整秒為準。
	s := &session{id: ids.New(), userID: userID, now: now.UnixMilli(), expires: time.Unix(now.Unix(), 0).Add(ttl).Unix() * 1000}
	s.Token, err = auth.Sign(keys, auth.Claims{UserID: userID, SessionID: s.id}, ttl, now)
	return s, err
}

// save 對應 createLoginSession(id, 0, {})：沒有標頭時的裝置名稱與來源。
func (s *session) save(ctx context.Context, tx pgx.Tx) error {
	_, err := tx.Exec(ctx, `INSERT INTO login_sessions (id, user_id, token_hash, device_name, ip_address, user_agent, device_id, login_at, last_seen_at, expires_at, revoked_at)
		VALUES ($1,$2,$3,'未知裝置','unknown','','',$4,$4,$5,0)`, s.id, s.userID, auth.HashToken(s.Token), s.now, s.expires)
	return err
}

func (k *kit) login(ctx context.Context, user string) (*session, error) {
	s, err := k.newSession(ctx, user, k.now())
	if err != nil {
		return nil, err
	}
	return s, k.store.InTx(ctx, func(tx pgx.Tx) error { return s.save(ctx, tx) })
}

type counted struct {
	Count int64 `json:"count"`
}

// ageLogins 讓所有登入看起來是十分鐘以前，超過重新驗證身分的五分鐘期限。
func (k *kit) ageLogins(ctx context.Context, user string) (counted, error) {
	tag, err := k.store.Pool.Exec(ctx, "UPDATE login_sessions SET login_at = login_at - 600000 WHERE user_id = $1", user)
	return counted{tag.RowsAffected()}, err
}

func (k *kit) countPasskeys(ctx context.Context, user string) (out counted, err error) {
	err = k.store.Pool.QueryRow(ctx, "SELECT count(*) FROM passkey_credentials WHERE user_id = $1", user).Scan(&out.Count)
	return out, err
}

// secret 是沒有啟用金鑰環時的簽章金鑰，對應 process.env.JWT_SECRET。
type secret string

func (s secret) Active() (string, []byte, bool) { return "", nil, false }
func (s secret) Legacy() ([]byte, error)        { return []byte(s), nil }
func (s secret) ByID(string) ([]byte, error)    { return nil, errors.New("沒有啟用金鑰環") }

// signingKey 只接受 JWT_SECRET，不讀 ENV_PATH，避免碰到正式設定。
// 金鑰環已啟用時，Node 只接受金鑰環簽發的憑證，這裡就不簽發無效的憑證。
func (k *kit) signingKey(ctx context.Context) (auth.Keys, error) {
	var enabled bool
	if err := k.store.Pool.QueryRow(ctx, "SELECT coalesce((SELECT enabled FROM keyring_control WHERE id = 1), 0) = 1").Scan(&enabled); err != nil {
		return nil, err
	}
	if enabled {
		return nil, errors.New("測試資料庫已啟用金鑰環，testkit 目前只支援 JWT_SECRET")
	}
	value := k.env.Get("JWT_SECRET")
	if value == "" || value == "please-change-this-secret" {
		return nil, errors.New("請設定 JWT_SECRET，內容要和測試中的伺服器相同")
	}
	return secret(value), nil
}

type category struct {
	ID       string `json:"id"`
	Name     string `json:"name"`
	Type     string `json:"type"`
	ParentID string `json:"parentId"`
}

// seedCategory 對應 createE2EExpenseCategory 與 createE2EIncomeCategory。
func (k *kit) seedCategory(ctx context.Context, user string, c category) (*category, error) {
	color, ok := map[string]string{"income": "#22c55e", "expense": "#ef4444"}[c.Type]
	if !ok || c.Name == "" {
		return nil, errors.New("需要 -name，-type 只能是 expense 或 income")
	}
	c.ID = ids.New()
	_, err := k.store.Pool.Exec(ctx, `INSERT INTO categories (id, user_id, name, type, color, parent_id) VALUES ($1,$2,$3,$4,$5,$6)`,
		c.ID, user, c.Name, c.Type, color, c.ParentID)
	return &c, err
}

type stock struct {
	ID     string `json:"id"`
	Symbol string `json:"symbol"`
	Name   string `json:"name"`
	Market string `json:"-"` // testUser.ts 的回傳值沒有市場別
}

// seedStock 對應 createE2EStock。
func (k *kit) seedStock(ctx context.Context, user string, s stock) (*stock, error) {
	s = stock{ids.New(), cmp.Or(s.Symbol, "2330"), cmp.Or(s.Name, "台積電"), cmp.Or(s.Market, "TW")}
	if _, err := k.store.Pool.Exec(ctx, `INSERT INTO stocks (id, user_id, symbol, market, name, shares, avg_cost, currency) VALUES ($1,$2,$3,$4,$5,0,0,'TWD')`,
		s.ID, user, s.Symbol, s.Market, s.Name); err != nil {
		return nil, err
	}
	// 從 SQLite 搬來的資料庫沒有這個欄位。
	_, err := k.store.Pool.Exec(ctx, `UPDATE stocks SET created_at = $1 WHERE id = $2`, k.now().UnixMilli(), s.ID)
	if pg, ok := errors.AsType[*pgconn.PgError](err); ok && pg.Code == "42703" {
		err = nil
	}
	return &s, err
}

// transaction 的欄位和 createE2ETransaction 的 options 相同，都可以省略。
type transaction struct {
	Type             string   `json:"type"`
	Amount           *float64 `json:"amount"`
	Currency         *string  `json:"currency"`
	OriginalAmount   float64  `json:"originalAmount"`
	Date             string   `json:"date"`
	Note             string   `json:"note"`
	CategoryID       *string  `json:"categoryId"`
	ExcludeFromStats bool     `json:"excludeFromStats"`
}

type transactionIDs struct {
	IDs []string `json:"ids"`
}

// seedTransactions 對應逐筆呼叫 createE2ETransaction，全部成功才寫入。
func (k *kit) seedTransactions(ctx context.Context, user string, list []transaction) (*transactionIDs, error) {
	if len(list) == 0 {
		return nil, errors.New("沒有要建立的交易")
	}
	out := &transactionIDs{}
	return out, k.store.InTx(ctx, func(tx pgx.Tx) error {
		out.IDs = nil // 交易重跑時重新計算
		now := k.now()
		for _, item := range list {
			amount, currency, excluded := 1000.0, "TWD", 0
			if item.Amount != nil {
				amount = *item.Amount
			}
			if item.Currency != nil {
				currency = *item.Currency
			}
			if item.ExcludeFromStats {
				excluded = 1
			}
			id := ids.New()
			if _, err := tx.Exec(ctx, `INSERT INTO transactions (id, user_id, type, amount, currency, original_amount, date, note, category_id, account_id, exclude_from_stats, created_at, updated_at)
				VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,
					(SELECT '' FROM pg_attribute WHERE attrelid = 'transactions'::regclass AND attname = 'account_id' AND attnotnull),$10,$11,$11)`, id, user, cmp.Or(item.Type, "expense"), amount, currency, item.OriginalAmount,
				cmp.Or(item.Date, now.UTC().Format(time.DateOnly)), cmp.Or(item.Note, "E2E seed"), item.CategoryID, excluded, now.UnixMilli()); err != nil {
				return err
			}
			out.IDs = append(out.IDs, id)
		}
		return nil
	})
}

type cleaned struct {
	ID string `json:"id"`
	// Failed 是沒有刪除成功的資料表。testUser.ts 會直接略過，這裡列出來方便查原因。
	Failed []string `json:"failed"`
}

// cleanup 對應 deleteE2ETestUser，資料表與順序相同，一個失敗不影響其他。
func (k *kit) cleanup(ctx context.Context, user string) (*cleaned, error) {
	out := &cleaned{ID: user}
	for _, table := range []string{
		"transactions", "budgets", "stocks", "stock_transactions", "stock_dividends", "stock_recurring", "recurring",
		"accounts", "categories", "login_sessions", "passkey_credentials", "deleted_defaults", "user_settings", "exchange_rates",
		"exchange_rate_settings", "stock_settings", "data_operation_audit_log", "login_audit_logs", "users",
	} {
		column := "user_id"
		if table == "users" {
			column = "id"
		}
		if _, err := k.store.Pool.Exec(ctx, "DELETE FROM "+pgx.Identifier{table}.Sanitize()+" WHERE "+column+" = $1", user); err != nil {
			if ctx.Err() != nil {
				return nil, err
			}
			out.Failed = append(out.Failed, table)
		}
	}
	return out, nil
}
