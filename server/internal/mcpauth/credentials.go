package mcpauth

import (
	"context"
	"errors"
	"fmt"
	"strings"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// maxActiveCredentials 對應 MAX_ACTIVE_MCP_CREDENTIALS。
const maxActiveCredentials = 20

const personalPrefix = "ap_mcp_"

var errTooManyCredentials = fmt.Errorf("啟用中的 MCP 存取憑證已達上限（%d 組），請先撤銷既有憑證再新增", maxActiveCredentials)

// credentialView 對應 serializeCredential 的結果。
type credentialView struct {
	ReadTools       *[]string `json:"readTools,omitzero"`
	ID              string    `json:"id"`
	Name            string    `json:"name"`
	Status          string    `json:"status"`
	AllowCreate     bool      `json:"allowCreate"`
	AllowUpdateNote bool      `json:"allowUpdateNote"`
	CreatedAt       string    `json:"createdAt"`
	LastUsedAt      *string   `json:"lastUsedAt"`
	ExpiresAt       *string   `json:"expiresAt"`
}

func viewCredential(row dbq.McpAuthListCredentialsRow, now int64) credentialView {
	v := credentialView{ReadTools: selectedTools(row.ReadTools),
		ID: row.ID, Name: row.Name, Status: "active", AllowCreate: row.AllowCreate == 1, AllowUpdateNote: row.AllowUpdateNote == 1,
		CreatedAt: usertime.ISOMillis(row.CreatedAt), LastUsedAt: isoOrNil(row.LastUsedAt), ExpiresAt: isoOrNil(row.ExpiresAt),
	}
	switch {
	case value(row.RevokedAt) != 0:
		v.Status = "revoked"
	case value(row.ExpiresAt) != 0 && value(row.ExpiresAt) <= now:
		v.Status = "expired"
	}
	return v
}

func value[T any](p *T) T {
	if p == nil {
		var zero T
		return zero
	}
	return *p
}

func isoOrNil(ms *int64) *string {
	if value(ms) == 0 {
		return nil
	}
	return new(usertime.ISOMillis(*ms))
}

// createCredential 對應 createMcpCredential。expiresAt 是毫秒，0 代表不會到期。
// 回傳的 token 是唯一一次看得到原文的機會。
func (s *Service) createCredential(ctx context.Context, by auth.Identity, name string, expiresAt int64) (created credentialView, token string, err error) {
	now := s.d.NowMS()
	row := dbq.McpAuthListCredentialsRow{ReadTools: "*", Name: name, CreatedAt: now, ExpiresAt: &expiresAt}
	err = s.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		// 上鎖後才數，同時送出的請求才不會一起超過上限。
		if err := store.LockOwner(ctx, tx, "mcp-credentials", by.OwnerID); err != nil {
			return err
		}
		if err := auth.HoldLogin(ctx, tx, by); err != nil {
			return err
		}
		q := dbq.New(tx)
		active, err := q.McpAuthActiveCredentials(ctx, dbq.McpAuthActiveCredentialsParams{UserID: by.OwnerID, Now: now})
		if err != nil {
			return err
		}
		if active >= maxActiveCredentials {
			return errTooManyCredentials
		}
		row.ID, token = ids.New(), opaque(personalPrefix)
		return q.McpAuthInsertCredential(ctx, dbq.McpAuthInsertCredentialParams{
			ID: row.ID, UserID: by.OwnerID, Name: name, TokenHash: digest(token), CreatedAt: now, ExpiresAt: expiresAt,
		})
	})
	return viewCredential(row, now), token, err
}

// VerifyToken 對應 verifyMcpToken，並更新最後使用時間。
// 憑證不存在、已撤銷、已到期或帳號停用時回傳 nil, nil；error 只代表資料庫出錯。
func (s *Service) VerifyToken(ctx context.Context, plaintext string) (*Credential, error) {
	row, err := dbq.New(s.d.Store.Pool).McpAuthUseCredential(ctx, dbq.McpAuthUseCredentialParams{TokenHash: digest(plaintext), Now: s.d.NowMS()})
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	return &Credential{ReadTools: selectedTools(row.ReadTools), ID: row.ID, UserID: row.UserID, Name: row.Name, AllowCreate: row.AllowCreate == 1, AllowUpdateNote: row.AllowUpdateNote == 1}, nil
}

func (s *Service) listCredentials(ctx context.Context, userID string) ([]credentialView, error) {
	rows, err := dbq.New(s.d.Store.Pool).McpAuthListCredentials(ctx, userID)
	if err != nil {
		return nil, err
	}
	now, out := s.d.NowMS(), make([]credentialView, len(rows))
	for i, row := range rows {
		out[i] = viewCredential(row, now)
	}
	return out, nil
}

// revokeCredential 對應 revokeMcpCredential。找不到、不是本人的或已撤銷時回傳 false。
func (s *Service) revokeCredential(ctx context.Context, userID, id string) (bool, error) {
	n, err := dbq.New(s.d.Store.Pool).McpAuthRevokeCredential(ctx, dbq.McpAuthRevokeCredentialParams{Now: s.d.NowMS(), ID: id, UserID: userID})
	return n > 0, err
}

// permissions 是要修改的授權內容，nil 代表維持原狀。
type permissions struct {
	create, updateNote, expiry *int64
	tools                      *string
}

// nil 是沿用舊版所有查詢，空清單是停用全部查詢。
func selectedTools(raw string) *[]string {
	if raw == "*" {
		return nil
	}
	return new(strings.Fields(raw))
}

// setCredentialPermissions 對應 setMcpCredentialAllowCreate 與 setMcpCredentialAllowUpdateNote。
// 兩個權限一次寫入，不會只改到一半。找不到或已撤銷時回傳 nil。
func (s *Service) setCredentialPermissions(ctx context.Context, userID, id string, p permissions) (*credentialView, error) {
	row, err := dbq.New(s.d.Store.Pool).McpAuthSetCredentialPermissions(ctx, dbq.McpAuthSetCredentialPermissionsParams{
		NewExpiry: p.expiry, Tools: p.tools, Now: s.d.NowMS(), AllowCreate: p.create, AllowUpdateNote: p.updateNote, ID: id, UserID: userID,
	})
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	return new(viewCredential(dbq.McpAuthListCredentialsRow(row), s.d.NowMS())), nil
}

// connectionView 是一個已連接的 AI 工具。
type connectionView struct {
	ReadTools        *[]string `json:"readTools,omitzero"`
	ExpiresAt        *string   `json:"expiresAt,omitempty"`
	ClientID         string    `json:"clientId"`
	ClientName       string    `json:"clientName"`
	AllowCreate      bool      `json:"allowCreate"`
	AllowUpdateNote  bool      `json:"allowUpdateNote"`
	FirstConnectedAt string    `json:"firstConnectedAt"`
	LastUsedAt       string    `json:"lastUsedAt"`
}

func viewConnection(row dbq.McpAuthListConnectionsRow) connectionView {
	return connectionView{ReadTools: selectedTools(row.ReadTools), ExpiresAt: isoOrNil(&row.ExpiresAt),
		ClientID: row.ClientID, ClientName: row.ClientName, AllowCreate: row.AllowCreate == 1, AllowUpdateNote: row.AllowUpdateNote == 1,
		FirstConnectedAt: usertime.ISOMillis(row.FirstConnectedAt), LastUsedAt: usertime.ISOMillis(row.LastUsedAt),
	}
}

// listConnections 對應 listMcpOAuthConnections，只列出授權還有效的 AI 工具。
func (s *Service) listConnections(ctx context.Context, userID string) ([]connectionView, error) {
	rows, err := dbq.New(s.d.Store.Pool).McpAuthListConnections(ctx, dbq.McpAuthListConnectionsParams{UserID: userID, Now: s.d.NowMS()})
	if err != nil {
		return nil, err
	}
	out := make([]connectionView, len(rows))
	for i, row := range rows {
		out[i] = viewConnection(row)
	}
	return out, nil
}

// setConnectionPermissions 對應 setMcpOAuthConnectionAllowCreate 與 setMcpOAuthConnectionAllowUpdateNote。
// 找不到或超過使用者設定的期限時回傳 nil。
func (s *Service) setConnectionPermissions(ctx context.Context, userID, clientID string, p permissions) (*connectionView, error) {
	row, err := dbq.New(s.d.Store.Pool).McpAuthSetConnectionPermissions(ctx, dbq.McpAuthSetConnectionPermissionsParams{
		NewExpiry: p.expiry, Tools: p.tools, Now: s.d.NowMS(), AllowCreate: p.create, AllowUpdateNote: p.updateNote, UserID: userID, ClientID: clientID,
	})
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	return new(viewConnection(dbq.McpAuthListConnectionsRow(row))), nil
}

// disconnect 切斷一個 AI 工具：權杖、還沒兌換的授權碼與連線紀錄。沒有這個連線時回傳 false。
// 和換發用同一把鎖，正在換發的那一組也會失效；使用者關掉網頁也要做完。
func (s *Service) disconnect(ctx context.Context, userID, clientID string) (found bool, err error) {
	ctx, cancel := detached(ctx)
	defer cancel()
	err = s.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		if err := lockGrants(ctx, tx, userID); err != nil {
			return err
		}
		q, now := dbq.New(tx), s.d.NowMS()
		if err := q.McpAuthConsumeClientCodes(ctx, dbq.McpAuthConsumeClientCodesParams{Now: now, UserID: userID, ClientID: clientID}); err != nil {
			return err
		}
		tokens, err := q.McpAuthRevokeClientTokens(ctx, dbq.McpAuthRevokeClientTokensParams{Now: now, UserID: userID, ClientID: clientID})
		if err != nil {
			return err
		}
		known, err := q.McpAuthForgetConnection(ctx, dbq.McpAuthForgetConnectionParams{UserID: userID, ClientID: clientID})
		found = tokens+known > 0
		return err
	})
	return found, err
}

// RevokeAll 切斷一個人所有的 AI 工具：手動憑證、OAuth 權杖、還沒兌換的授權碼與連線紀錄。
// 回傳原本有效的連線數，也就是手動憑證數加上仍有授權的 AI 工具數。
// 呼叫前要先鎖住使用者（FOR UPDATE），見 auth.HoldUser。
func RevokeAll(ctx context.Context, tx pgx.Tx, userID string, now int64) (int64, error) {
	q := dbq.New(tx)
	credentials, err := q.McpAuthRevokeAllCredentials(ctx, dbq.McpAuthRevokeAllCredentialsParams{Now: now, UserID: userID})
	if err != nil {
		return 0, err
	}
	if err := q.McpAuthConsumeAllCodes(ctx, dbq.McpAuthConsumeAllCodesParams{Now: now, UserID: userID}); err != nil {
		return 0, err
	}
	tools, err := q.McpAuthRevokeAllTokens(ctx, dbq.McpAuthRevokeAllTokensParams{Now: now, UserID: userID})
	if err != nil {
		return 0, err
	}
	return credentials + tools, q.McpAuthForgetConnections(ctx, userID)
}
