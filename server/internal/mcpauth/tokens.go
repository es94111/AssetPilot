package mcpauth

import (
	"context"
	"errors"
	"slices"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/store"
)

// oauthLock 讓同一個使用者的兌換、換發與撤銷排隊。
//
// 授權碼與更新權杖只能用一次，靠的是 UPDATE 的更新筆數，過渡期 Node 沒有上鎖也守得住。
// 這把鎖防的是另一件事：撤銷整組權杖的同時，另一個請求正好換發出新的權杖而逃過撤銷。
const oauthLock = "mcp-oauth"

// AuthorizationRequest 是授權頁網址或表單帶來的參數，都還沒檢查過。
type AuthorizationRequest struct {
	ResponseType  string
	RedirectURI   string
	Challenge     string // code_challenge
	ChallengeMode string // code_challenge_method
	Scope         string
	Resource      string
}

// Authorization 是通過檢查、可以交給使用者同意的授權內容。
type Authorization struct {
	RedirectURI string
	Challenge   string
	Scopes      []string
	Resource    string
}

// Authorize 對應 validateAuthorizationRequest。expectedResource 是 URLs 的 Resource。
//
// 授權頁的順序：Client 找不到、或 Client.AllowsRedirect 為 false 時就地顯示錯誤，絕不轉址；
// 之後 Authorize 的錯誤才用 RedirectURL 帶著 error 送回 AI 工具。
func (c *Client) Authorize(r AuthorizationRequest, expectedResource string) (*Authorization, error) {
	if r.ResponseType != "code" {
		return nil, fail("unsupported_response_type", "response_type must be code")
	}
	if !c.AllowsRedirect(r.RedirectURI) {
		return nil, fail("invalid_redirect_uri", "redirect_uri is not registered for this client")
	}
	if err := validateChallenge(r.Challenge, r.ChallengeMode); err != nil {
		return nil, err
	}
	scopes, err := parseScopes(r.Scope)
	if err != nil {
		return nil, err
	}
	if err := validateResource(r.Resource, expectedResource); err != nil {
		return nil, err
	}
	return &Authorization{r.RedirectURI, r.Challenge, scopes, expectedResource}, nil
}

// Result 是送回 AI 工具的授權結果，空字串的欄位不會帶上。
type Result struct{ Code, Error, Description, State, Issuer string }

// ErrorResult 把錯誤轉成可以送回 AI 工具的結果，非預期的錯誤不透露細節。
func ErrorResult(err error, state, issuer string) Result {
	body, _ := describe(err)
	return Result{Error: body.Error, Description: body.Description, State: state, Issuer: issuer}
}

// RedirectURL 把授權結果加到返回網址。redirectURI 必須先通過 Client.AllowsRedirect。
func RedirectURL(redirectURI string, r Result) (string, error) {
	u, ok := parseURL(redirectURI)
	if !ok {
		return "", errors.New("返回網址無法解析")
	}
	for _, p := range []param{
		{"error", r.Error}, {"error_description", r.Description}, {"code", r.Code}, {"state", r.State}, {"iss", r.Issuer},
	} {
		if p.value != "" {
			u.setParam(p.name, p.value)
		}
	}
	return u.href(), nil
}

// lockGrants 要在讀寫授權碼或權杖之前呼叫。除了 oauthLock，也擋住復原帳號時的全部撤銷。
func lockGrants(ctx context.Context, tx pgx.Tx, userID string) error {
	if err := store.LockOwner(ctx, tx, oauthLock, userID); err != nil {
		return err
	}
	return auth.HoldUser(ctx, tx, userID)
}

// issueCode 對應 issueMcpAuthorizationCode。登入在按下「允許」之後被撤銷時，不發出授權碼。
func (s *Service) issueCode(ctx context.Context, by auth.Identity, c *Client, a *Authorization) (string, error) {
	if err := s.pruneHourly(ctx); err != nil {
		return "", err
	}
	now, code := s.d.NowMS(), opaque(codePrefix)
	err := s.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		if err := auth.HoldLogin(ctx, tx, by); err != nil {
			return err
		}
		return dbq.New(tx).McpAuthInsertCode(ctx, dbq.McpAuthInsertCodeParams{
			CodeHash: digest(code), UserID: by.ActorID, ClientID: c.ID, ClientName: c.Name, RedirectUri: a.RedirectURI, CodeChallenge: a.Challenge,
			Resource: a.Resource, Scope: strings.Join(a.Scopes, " "), CreatedAt: now, ExpiresAt: now + codeTTL.Milliseconds(),
		})
	})
	if err != nil {
		return "", err
	}
	return code, dbq.New(s.d.Store.Pool).McpAuthPruneCodes(ctx, now-codeTTL.Milliseconds())
}

// tokenResponse 對應 McpOAuthTokenResponse。
type tokenResponse struct {
	AccessToken  string `json:"access_token"`
	TokenType    string `json:"token_type"`
	ExpiresIn    int64  `json:"expires_in"`
	RefreshToken string `json:"refresh_token,omitzero"`
	Scope        string `json:"scope"`
}

// insertPair 對應 insertTokenPair。base 的 TokenHash、TokenType 與時間由這裡填。
func insertPair(ctx context.Context, q *dbq.Queries, base dbq.McpAuthInsertTokenParams, now int64, refresh bool) (*tokenResponse, error) {
	insert := func(prefix, kind string, ttl time.Duration) (string, error) {
		token, row := opaque(prefix), base
		row.TokenHash, row.TokenType, row.IssuedAt, row.ExpiresAt = digest(token), kind, now, now+ttl.Milliseconds()
		return token, q.McpAuthInsertToken(ctx, row)
	}
	out := &tokenResponse{TokenType: "Bearer", ExpiresIn: int64(accessTTL / time.Second), Scope: base.Scope}
	var err error
	if out.AccessToken, err = insert(AccessTokenPrefix, "access", accessTTL); err == nil && refresh {
		out.RefreshToken, err = insert(refreshTokenPrefix, "refresh", refreshTTL)
	}
	return out, err
}

var errBadCode = fail("invalid_grant", "Authorization code is invalid, expired, already used, or bound to another request")

type codeExchange struct{ code, verifier, redirectURI, resource string }

// exchangeCode 對應 exchangeMcpAuthorizationCode。檢查不通過時整筆還原，授權碼不會被消耗。
func (s *Service) exchangeCode(ctx context.Context, c *Client, in codeExchange, expectedResource string) (tokens *tokenResponse, err error) {
	if err := validateResource(in.resource, expectedResource); err != nil {
		return nil, err
	}
	if !isOpaque(in.code, codePrefix) {
		return nil, errBadCode
	}
	hash := digest(in.code)
	err = s.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		q := dbq.New(tx)
		owner, err := q.McpAuthCodeOwner(ctx, hash)
		if errors.Is(err, pgx.ErrNoRows) {
			return errBadCode
		}
		if err != nil {
			return err
		}
		if err := lockGrants(ctx, tx, owner); err != nil {
			return err
		}
		row, err := q.McpAuthCode(ctx, hash)
		if errors.Is(err, pgx.ErrNoRows) { // 剛被清理掉
			return errBadCode
		}
		if err != nil {
			return err
		}
		now := s.d.NowMS()
		if value(row.ConsumedAt) != 0 || row.ExpiresAt <= now || row.ClientID != c.ID || row.RedirectUri != in.redirectURI || row.Resource != expectedResource {
			return errBadCode
		}
		if ok, err := verifyPKCE(in.verifier, row.CodeChallenge); err != nil {
			return err
		} else if !ok {
			return fail("invalid_grant", "code_verifier does not match the PKCE challenge")
		}
		if n, err := q.McpAuthConsumeCode(ctx, dbq.McpAuthConsumeCodeParams{Now: now, CodeHash: hash}); err != nil {
			return err
		} else if n != 1 {
			return fail("invalid_grant", "Authorization code has already been used")
		}
		if active, err := q.McpAuthUserActive(ctx, row.UserID); err != nil {
			return err
		} else if !active {
			return fail("invalid_grant", "The AssetPilot account is unavailable")
		}
		// 再次同意時，先讓已過期的舊授權整組失效，避免舊權杖復活。
		if _, err := tx.Exec(ctx, `UPDATE mcp_oauth_tokens t SET revoked_at=$3
           FROM mcp_oauth_connections c WHERE t.user_id=$1 AND t.client_id=$2 AND c.user_id=t.user_id
           AND c.client_id=t.client_id AND c.expires_at>0 AND c.expires_at<=$3 AND COALESCE(t.revoked_at,0)=0`, row.UserID, row.ClientID, now); err != nil {
			return err
		}
		live, err := q.McpAuthHasLiveToken(ctx, dbq.McpAuthHasLiveTokenParams{UserID: row.UserID, ClientID: row.ClientID, Now: now})
		if err != nil {
			return err
		}
		tokens, err = insertPair(ctx, q, dbq.McpAuthInsertTokenParams{
			FamilyID: ids.New(), UserID: row.UserID, ClientID: row.ClientID, ClientName: row.ClientName, Resource: row.Resource, Scope: row.Scope,
		}, now, slices.Contains(c.GrantTypes, refreshGrant))
		if err != nil {
			return err
		}
		return q.McpAuthSaveConnection(ctx, dbq.McpAuthSaveConnectionParams{
			UserID: row.UserID, ClientID: row.ClientID, ClientName: row.ClientName, Now: now, KeepPermissions: live,
		})
	})
	if err != nil {
		return nil, err
	}
	return tokens, nil
}

var (
	errBadRefresh = fail("invalid_grant", "Refresh token is invalid for this client or resource")
	errReused     = fail("invalid_grant", "Refresh token reuse was detected; this token family has been revoked")
	errRotated    = fail("invalid_grant", "Refresh token has already been rotated")
)

// exchangeRefresh 對應 exchangeMcpRefreshToken。更新權杖每次換發後就失效，
// 舊的再被使用代表可能外洩，同一次授權發出的權杖會全部撤銷。
func (s *Service) exchangeRefresh(ctx context.Context, c *Client, token, scope, resource, expectedResource string) (tokens *tokenResponse, err error) {
	if !slices.Contains(c.GrantTypes, refreshGrant) {
		return nil, fail("unsupported_grant_type", "This client is not registered for refresh_token grants")
	}
	if err := validateResource(resource, expectedResource); err != nil {
		return nil, err
	}
	requested, err := parseScopes(scope)
	if err != nil {
		return nil, err
	}
	if !isOpaque(token, refreshTokenPrefix) {
		return nil, errBadRefresh
	}
	ctx, cancel := detached(ctx)
	defer cancel()
	hash := digest(token)
	var owner dbq.McpAuthTokenOwnerRow
	var rejected error // 要先提交撤銷才能拒絕，不能當成交易的錯誤回傳
	err = s.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		tokens, rejected = nil, nil
		q := dbq.New(tx)
		if owner, err = q.McpAuthTokenOwner(ctx, hash); errors.Is(err, pgx.ErrNoRows) {
			return errBadRefresh
		} else if err != nil {
			return err
		}
		if err := lockGrants(ctx, tx, owner.UserID); err != nil {
			return err
		}
		row, err := q.McpAuthRefreshToken(ctx, hash)
		if err != nil && !errors.Is(err, pgx.ErrNoRows) {
			return err
		}
		now := s.d.NowMS()
		if err != nil || row.ClientID != c.ID || row.Resource != expectedResource {
			return errBadRefresh
		}
		if value(row.RevokedAt) != 0 {
			rejected = errReused
			if value(row.ReplacedByHash) == "" { // 由使用者撤銷的，整組早已失效
				return nil
			}
			return q.McpAuthRevokeFamily(ctx, dbq.McpAuthRevokeFamilyParams{Now: now, FamilyID: row.FamilyID})
		}
		if row.ExpiresAt <= now || row.UserIsActive != 1 || (row.GrantExpiry != 0 && row.GrantExpiry <= now) {
			return fail("invalid_grant", "Refresh token is expired or its AssetPilot account is unavailable")
		}
		granted, err := parseScopes(row.Scope)
		if err != nil {
			return err
		}
		if slices.ContainsFunc(requested, func(s string) bool { return !slices.Contains(granted, s) }) {
			return fail("invalid_scope", "Refresh cannot expand the originally granted scope")
		}
		tokens, err = insertPair(ctx, q, dbq.McpAuthInsertTokenParams{
			FamilyID: row.FamilyID, UserID: row.UserID, ClientID: row.ClientID, ClientName: row.ClientName, Resource: row.Resource,
			Scope: strings.Join(requested, " "),
		}, now, true)
		if err != nil {
			return err
		}
		n, err := q.McpAuthRotateRefreshToken(ctx, dbq.McpAuthRotateRefreshTokenParams{Now: now, ReplacedBy: digest(tokens.RefreshToken), TokenHash: hash})
		if err == nil && n != 1 {
			return errRotated
		}
		return err
	})
	if errors.Is(err, errRotated) { // 只有過渡期會發生：Node 沒有上鎖，搶先換發了
		err = errors.Join(err, s.revokeFamily(ctx, owner))
	}
	if err = errors.Join(err, rejected); err != nil {
		return nil, err
	}
	return tokens, nil
}

// detached 讓撤銷與換發做完，不因為對方中斷連線而取消。
// 否則拿著外洩權杖的人只要馬上斷線，就能避免整組權杖被撤銷。
func detached(ctx context.Context) (context.Context, context.CancelFunc) {
	return context.WithTimeout(context.WithoutCancel(ctx), 10*time.Second)
}

func (s *Service) revokeFamily(ctx context.Context, owner dbq.McpAuthTokenOwnerRow) error {
	return s.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		if err := lockGrants(ctx, tx, owner.UserID); err != nil {
			return err
		}
		return dbq.New(tx).McpAuthRevokeFamily(ctx, dbq.McpAuthRevokeFamilyParams{Now: s.d.NowMS(), FamilyID: owner.FamilyID})
	})
}

// revokeToken 對應 revokeMcpOAuthToken。看不懂或不屬於這個用戶端的權杖不處理，也不算錯誤。
func (s *Service) revokeToken(ctx context.Context, c *Client, token string) error {
	if !isOpaque(token, AccessTokenPrefix) && !isOpaque(token, refreshTokenPrefix) {
		return nil
	}
	ctx, cancel := detached(ctx)
	defer cancel()
	owner, err := dbq.New(s.d.Store.Pool).McpAuthTokenOwner(ctx, digest(token))
	if errors.Is(err, pgx.ErrNoRows) || err == nil && owner.ClientID != c.ID {
		return nil
	}
	if err != nil {
		return err
	}
	return s.revokeFamily(ctx, owner)
}

// VerifyOAuthAccessToken 對應 verifyMcpOAuthAccessToken，回傳方式與 VerifyToken 相同。
// resource 是 URLs 的 Resource，發給其他網址的權杖不能用。
func (s *Service) VerifyOAuthAccessToken(ctx context.Context, token, resource string) (*Credential, error) {
	if !isOpaque(token, AccessTokenPrefix) {
		return nil, nil
	}
	row, err := dbq.New(s.d.Store.Pool).McpAuthUseAccessToken(ctx, dbq.McpAuthUseAccessTokenParams{
		Now: s.d.NowMS(), TokenHash: digest(token), Resource: resource, Scope: OAuthScope,
	})
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	name := row.ClientName
	if name == "" {
		name = row.ClientID
	}
	return &Credential{ReadTools: selectedTools(row.ReadTools), ID: "oauth:" + row.FamilyID, UserID: row.UserID, Name: name, AllowCreate: row.AllowCreate == 1, AllowUpdateNote: row.AllowUpdateNote == 1}, nil
}
