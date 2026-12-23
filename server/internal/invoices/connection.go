package invoices

import (
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"errors"
	"net/http"
	"regexp"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/keyring"
)

var providerToken = regexp.MustCompile(`^inv_[A-Za-z0-9_-]{1,512}$`)

// detached 讓使用者中途離開時，同步與連線設定仍會做完，和 Node 相同。
// 向發票存摺查詢另有 90 秒的期限，這裡再留時間寫入資料庫。
func detached(r *http.Request) (context.Context, context.CancelFunc) {
	return context.WithTimeout(context.WithoutCancel(r.Context()), syncTimeout+time.Minute)
}

// encryptionKey 對應 encryptionKey，每個使用者用自己的衍生金鑰。沒有設定或格式錯誤時回傳空字串。
func (s *Service) encryptionKey(ownerID string) string {
	raw := jsin.Trim(s.d.Env.Get("INVOS_CONNECTION_ENCRYPTION_KEY"))
	key, err := base64.StdEncoding.DecodeString(raw)
	if err != nil || len(key) != 32 || base64.StdEncoding.EncodeToString(key) != raw {
		return ""
	}
	mac := hmac.New(sha256.New, key)
	mac.Write([]byte("assetpilot:invos-connection:v1:" + ownerID))
	return hex.EncodeToString(mac.Sum(nil))
}

func (s *Service) requireKey(ownerID string) (string, error) {
	key := s.encryptionKey(ownerID)
	if key == "" {
		return "", Error(http.StatusServiceUnavailable, "InvoiceIntegrationNotConfigured", "請由管理員設定發票存摺連線的加密金鑰")
	}
	return key, nil
}

// connection 讀取連線，沒有設定時兩個欄位都是空字串。revision 一定有值，可以用來判斷。
func connection(ctx context.Context, q *dbq.Queries, ownerID string) (dbq.InvoicesConnectionRow, error) {
	c, err := q.InvoicesConnection(ctx, ownerID)
	if errors.Is(err, pgx.ErrNoRows) {
		return c, nil
	}
	return c, err
}

// currentMethod 對應 getInvoiceAllocationMethod。
func currentMethod(ctx context.Context, q *dbq.Queries, ownerID string) (string, error) {
	method, err := q.InvoicesAllocationMethod(ctx, ownerID)
	if errors.Is(err, pgx.ErrNoRows) || err == nil && !allocationMethod(method) {
		return proportional, nil
	}
	return method, err
}

type settings struct {
	Configured       bool   `json:"configured"`
	Connected        bool   `json:"connected"`
	AllocationMethod string `json:"allocationMethod"`
}

// respondSettings 對應 getInvoiceSettings。加密金鑰更換後解不開舊的連線，顯示為未連線，讓使用者重新輸入。
func (s *Service) respondSettings(ctx context.Context, ownerID string) (*httpapi.Response, error) {
	key := s.encryptionKey(ownerID)
	out := settings{Configured: key != ""}
	err := s.d.Store.ReadSnapshot(ctx, func(tx pgx.Tx) error {
		q := dbq.New(tx)
		c, err := connection(ctx, q, ownerID)
		if err != nil {
			return err
		}
		if key != "" && c.Revision != "" {
			token, err := keyring.DecryptSecret(c.TokenCiphertext, key)
			out.Connected = err == nil && token != ""
		}
		out.AllocationMethod, err = currentMethod(ctx, q, ownerID)
		return err
	})
	if err != nil {
		return nil, err
	}
	return apitoken.JSON(http.StatusOK, out)
}

// saveSettings 對應 saveInvoiceSettings。token 為 nil 時只改分攤方式。
func (s *Service) saveSettings(ctx context.Context, ownerID, method string, token *string) error {
	var previous, ciphertext, revision string
	if token != nil {
		key, err := s.requireKey(ownerID)
		if err != nil {
			return err
		}
		if !providerToken.MatchString(*token) {
			return Invalid("請輸入發票存摺 App 的唯讀金鑰")
		}
		c, err := connection(ctx, dbq.New(s.d.Store.Pool), ownerID)
		if err != nil {
			return err
		}
		previous = c.Revision
		if err := s.verifyToken(ctx, *token); err != nil {
			return err
		}
		if ciphertext, err = keyring.EncryptSecret(*token, key); err != nil {
			return err
		}
		revision = ids.New()
	}
	return s.write(ctx, ownerID, func(q *dbq.Queries) error {
		err := q.InvoicesSetAllocationMethod(ctx, dbq.InvoicesSetAllocationMethodParams{
			UserID: ownerID, Method: method, UpdatedAt: new(s.d.NowMS()),
		})
		if err != nil || token == nil {
			return err
		}
		current, err := connection(ctx, q, ownerID)
		if err != nil {
			return err
		}
		if current.Revision != previous {
			return Error(http.StatusConflict, "InvoiceConnectionChanged", "發票存摺連線已變更，請重新設定")
		}
		return q.InvoicesSaveConnection(ctx, dbq.InvoicesSaveConnectionParams{
			UserID: ownerID, TokenCiphertext: ciphertext, Revision: revision,
		})
	})
}

// disconnect 對應 disconnectInvoiceProvider。
func (s *Service) disconnect(ctx context.Context, ownerID string) error {
	return s.write(ctx, ownerID, func(q *dbq.Queries) error { return q.InvoicesDeleteConnection(ctx, ownerID) })
}

// begin 登記這個使用者正在同步，已經在同步時回傳 false。
func (s *Service) begin(ownerID string) bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.syncing[ownerID] {
		return false
	}
	s.syncing[ownerID] = true
	return true
}

func (s *Service) end(ownerID string) {
	s.mu.Lock()
	defer s.mu.Unlock()
	delete(s.syncing, ownerID)
}

// sync 對應 syncInvoices。period 是空字串時同步發票存摺目前的期別。
func (s *Service) sync(ctx context.Context, ownerID, period string) (imported, error) {
	if !s.begin(ownerID) {
		return imported{}, Error(http.StatusConflict, "InvoiceSyncInProgress", "發票正在同步，請稍後再試")
	}
	defer s.end(ownerID)
	key, err := s.requireKey(ownerID)
	if err != nil {
		return imported{}, err
	}
	before, err := connection(ctx, dbq.New(s.d.Store.Pool), ownerID)
	if err != nil {
		return imported{}, err
	}
	if before.Revision == "" {
		return imported{}, Error(http.StatusConflict, "InvoiceConnectionRequired", "請先在發票頁設定發票存摺金鑰")
	}
	token, err := keyring.DecryptSecret(before.TokenCiphertext, key)
	if err != nil {
		return imported{}, Error(http.StatusConflict, "InvoiceConnectionRequired", "發票存摺金鑰需要重新設定")
	}
	period, source, err := s.fetchInvoices(ctx, token, period)
	if err != nil {
		return imported{}, err
	}
	var out imported
	err = s.write(ctx, ownerID, func(q *dbq.Queries) error {
		current, err := connection(ctx, q, ownerID)
		if err != nil {
			return err
		}
		if current.Revision != before.Revision {
			return Error(http.StatusConflict, "InvoiceConnectionChanged", "發票存摺連線已變更，請重新同步")
		}
		out, err = importInvoices(ctx, q, ownerID, period, source)
		return err
	})
	return out, err
}
