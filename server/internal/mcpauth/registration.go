package mcpauth

import (
	"context"
	"encoding/json"
	jsonv2 "encoding/json/v2"
	"errors"
	"net/http"
	"slices"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

const (
	maxClients      = 10_000
	unusedRetention = 30 * 24 * time.Hour
	pruneInterval   = time.Hour
)

// Client 對應 getMcpOAuthClient。先找已註冊的，找不到而 client_id 是網址時，
// 讀取對方公開的描述檔。都沒有時回傳 nil, nil。會對外連線，不能在交易裡呼叫。
func (s *Service) Client(ctx context.Context, clientID string) (*Client, error) {
	row, err := dbq.New(s.d.Store.Pool).McpAuthClient(ctx, clientID)
	if err == nil {
		return storedClient(row), nil
	}
	if !errors.Is(err, pgx.ErrNoRows) {
		return nil, err
	}
	if !isMetadataURL(clientID) {
		return nil, nil
	}
	return s.out.metadataClient(ctx, clientID)
}

// storedClient 對應 clientFromRow。舊資料看不懂的驗證方式當成 none。
func storedClient(row dbq.McpOauthClient) *Client {
	c := &Client{
		ID: row.ClientID, IssuedAt: row.ClientIDIssuedAt, Name: row.ClientName, RedirectURIs: jsonStrings(row.RedirectUris),
		AuthMethod: strings.ToLower(textx.Trim(row.TokenEndpointAuthMethod)), GrantTypes: jsonStrings(row.GrantTypes), Scope: row.Scope,
		URI: value(row.ClientUri), LogoURI: value(row.LogoUri), JWKSURI: value(row.JwksUri),
		secretHash: value(row.ClientSecretHash), secretExpiresAt: value(row.ClientSecretExpiresAt),
	}
	if !slices.Contains(authMethods, c.AuthMethod) {
		c.AuthMethod = authNone
	}
	if value(row.TokenEndpointAuthSigningAlg) == "RS256" {
		c.SigningAlg = "RS256"
	}
	if c.Scope == "" {
		c.Scope = OAuthScope
	}
	return c
}

// jsonStrings 對應 parseJsonArray，看不懂的內容當成空清單。
func jsonStrings(raw string) []string {
	var items []any
	if json.Unmarshal([]byte(raw), &items) != nil {
		return nil
	}
	out := make([]string, len(items))
	for i, item := range items {
		out[i] = jsString(item)
	}
	return out
}

// registeredClient 對應 serializeRegisteredClient 的結果。
type registeredClient struct {
	ID              string   `json:"client_id"`
	IssuedAt        int64    `json:"client_id_issued_at"`
	RedirectURIs    []string `json:"redirect_uris"`
	AuthMethod      string   `json:"token_endpoint_auth_method"`
	GrantTypes      []string `json:"grant_types"`
	ResponseTypes   []string `json:"response_types"`
	Name            string   `json:"client_name"`
	Scope           string   `json:"scope"`
	Secret          string   `json:"client_secret,omitzero"`
	SecretExpiresAt *int64   `json:"client_secret_expires_at,omitzero"`
	JWKSURI         string   `json:"jwks_uri,omitzero"`
	SigningAlg      string   `json:"token_endpoint_auth_signing_alg,omitzero"`
	URI             string   `json:"client_uri,omitzero"`
	LogoURI         string   `json:"logo_uri,omitzero"`
}

// register 對應 registerMcpOAuthClient。
//
// 就算對方登記為 none 也附上密鑰，因為有些用戶端一定要拿到才肯繼續。
func (s *Service) register(ctx context.Context, metadata any) (*registeredClient, error) {
	c, err := normalizeClient(metadata)
	if err != nil {
		return nil, err
	}
	now := s.d.NowMS()
	c.ID, c.IssuedAt = ids.UUID(), now/1000
	out := &registeredClient{
		ID: c.ID, IssuedAt: c.IssuedAt, RedirectURIs: c.RedirectURIs, AuthMethod: c.AuthMethod, GrantTypes: c.GrantTypes,
		ResponseTypes: []string{"code"}, Name: c.Name, Scope: c.Scope, JWKSURI: c.JWKSURI, SigningAlg: c.SigningAlg, URI: c.URI, LogoURI: c.LogoURI,
	}
	if c.AuthMethod != authPrivateKey {
		out.Secret, out.SecretExpiresAt = opaque(secretPrefix), new(int64(0))
		c.secretHash = digest(out.Secret)
	}
	redirects, err := jsonText(c.RedirectURIs)
	if err != nil {
		return nil, err
	}
	grants, err := jsonText(c.GrantTypes)
	if err != nil {
		return nil, err
	}
	err = s.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		// 總數有上限，整站的註冊要排隊才數得準。
		if err := store.LockOwner(ctx, tx, "mcp-oauth-clients", ""); err != nil {
			return err
		}
		q := dbq.New(tx)
		if err := prune(ctx, q, now); err != nil {
			return err
		}
		count, err := q.McpAuthClientCount(ctx)
		if err != nil {
			return err
		}
		if count >= maxClients {
			return &Error{"invalid_client_metadata", "OAuth client registration capacity has been reached", http.StatusTooManyRequests}
		}
		return q.McpAuthInsertClient(ctx, dbq.McpAuthInsertClientParams{
			ClientID: c.ID, ClientIDIssuedAt: c.IssuedAt, RedirectUris: redirects, TokenEndpointAuthMethod: c.AuthMethod,
			ClientSecretHash: &c.secretHash, ClientSecretExpiresAt: new(int64(0)), JwksUri: &c.JWKSURI, TokenEndpointAuthSigningAlg: &c.SigningAlg,
			GrantTypes: grants, ResponseTypes: `["code"]`, ClientName: c.Name, ClientUri: &c.URI, LogoUri: &c.LogoURI, Scope: c.Scope, CreatedAt: now,
		})
	})
	if err != nil {
		return nil, err
	}
	s.pruned()
	return out, nil
}

// jsonText 對應 JSON.stringify。第 1 版 encoding/json 會把 & 寫成 \u0026，所以用 v2。
func jsonText(list []string) (string, error) {
	b, err := jsonv2.Marshal(list)
	return string(b), err
}

func prune(ctx context.Context, q *dbq.Queries, now int64) error {
	audit := now - auditRetention.Milliseconds()
	return errors.Join(
		q.McpAuthPruneAssertions(ctx, audit),
		q.McpAuthPruneCodes(ctx, now-codeTTL.Milliseconds()),
		q.McpAuthPruneTokens(ctx, audit),
		q.McpAuthPruneClients(ctx, now-unusedRetention.Milliseconds()),
	)
}

func (s *Service) pruned() {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.prunedAt = s.d.Now()
}

// pruneHourly 對應 pruneMcpOAuthRecords(now)，最多每小時清理一次過期資料。
func (s *Service) pruneHourly(ctx context.Context) error {
	s.mu.Lock()
	due := s.d.Now().Sub(s.prunedAt) >= pruneInterval
	if due {
		s.prunedAt = s.d.Now()
	}
	s.mu.Unlock()
	if !due {
		return nil
	}
	return s.d.Store.InTx(ctx, func(tx pgx.Tx) error { return prune(ctx, dbq.New(tx), s.d.NowMS()) })
}
