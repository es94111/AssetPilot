package apitoken

import (
	"cmp"
	"errors"
	"net/http"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// RegisterSettings 登記設定頁管理權杖的 API，群組名稱 integrations。
func RegisterSettings(rt *httpapi.Router, d *core.Deps) {
	s := From(d)
	rt.API("integrations", "GET /api/user/api-tokens", d.Access.User(s.listTokens))
	rt.API("integrations", "POST /api/user/api-tokens", d.Access.User(s.createToken))
	rt.API("integrations", "PATCH /api/user/api-tokens/{id}", d.Access.User(s.editToken))
	rt.API("integrations", "DELETE /api/user/api-tokens/{id}", d.Access.User(s.revokeToken))
}

// RegisterV1 登記 /api/v1/me，群組名稱 v1。
func RegisterV1(rt *httpapi.Router, d *core.Deps) {
	s := From(d)
	rt.API("v1", "GET /api/v1/me", s.Guard(s.me))
}

// summary 對應 serializeApiToken。
type summary struct {
	ID         string  `json:"id"`
	Name       string  `json:"name"`
	Status     string  `json:"status"`
	Scopes     []Scope `json:"scopes"`
	Prefix     string  `json:"prefix"`
	CreatedAt  string  `json:"createdAt"`
	LastUsedAt *string `json:"lastUsedAt"`
	ExpiresAt  *string `json:"expiresAt"`
}

func summarize(row dbq.ApiTokenListRow, now int64) summary {
	return summary{
		ID: row.ID, Name: row.Name, Status: status(row.RevokedAt, row.ExpiresAt, now), Scopes: storedScopes(row.Scopes),
		Prefix: row.TokenPrefix, CreatedAt: isoTime(row.CreatedAt), LastUsedAt: isoOrNull(row.LastUsedAt), ExpiresAt: isoOrNull(row.ExpiresAt),
	}
}

func isoOrNull(ms *int64) *string {
	if value(ms) == 0 {
		return nil
	}
	s := isoTime(*ms)
	return &s
}

func (s *Service) listTokens(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	rows, err := dbq.New(s.d.Store.Pool).ApiTokenList(r.Context(), id.OwnerID)
	if err != nil {
		return nil, err
	}
	var body struct {
		Tokens []summary `json:"tokens"`
	}
	now := s.d.NowMS()
	for _, row := range rows {
		body.Tokens = append(body.Tokens, summarize(row, now))
	}
	return httpapi.JSON(http.StatusOK, body)
}

// auditMetadata 只記錄識別碼、名稱與權限，絕不加入權杖原文。
type auditMetadata struct {
	ID     string `json:"api_token_id"`
	Name   string `json:"api_token_name"`
	Scopes string `json:"api_token_scopes"`
}

func (s *Service) createToken(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body := jsin.Read(r.Body, 10<<20)
	expiresAt := int64(0)
	if v := body["expiresAt"]; jsin.Truthy(v) {
		var ok bool
		if expiresAt, ok = parseDate(v); !ok {
			return nil, httpapi.Reject(http.StatusBadRequest, "到期時間格式無效")
		}
		if expiresAt <= s.d.NowMS() {
			return nil, httpapi.Reject(http.StatusBadRequest, "到期時間必須為未來時間")
		}
	}
	name := ""
	if v := body["name"]; jsin.Truthy(v) {
		name = jsString(v)
	}
	row, secret, err := s.create(r.Context(), id, name, body["scopes"], expiresAt)
	var invalid *Error
	if errors.As(err, &invalid) {
		return nil, invalid.Reject()
	}
	if err != nil {
		return nil, err
	}
	s.d.Audit.SensitiveAction(r, id, "api_token_create", "", auditMetadata{row.ID, row.Name, row.Scopes})
	return httpapi.JSON(http.StatusCreated, struct {
		Token  summary `json:"token"`
		Secret string  `json:"secret"` // 只有這一次看得到原文
	}{summarize(row, row.CreatedAt), secret})
}

// editToken 只更新有送出的欄位。單一 UPDATE 同時驗證所有人、狀態與期限。
func (s *Service) editToken(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body := jsin.Read(r.Body, 64<<10)
	params := dbq.ApiTokenEditParams{ID: r.PathValue("id"), UserID: id.OwnerID, NowMs: s.d.NowMS()}
	if v, ok := body["scopes"]; ok {
		list, ok := v.([]any)
		if !ok {
			return nil, httpapi.Reject(400, "請提供權限清單")
		}
		for _, item := range list {
			if _, ok := item.(string); !ok {
				return nil, httpapi.Reject(400, "權限名稱必須是字串")
			}
		}
		scopes, err := ParseScopes(list)
		if err != nil {
			return nil, httpapi.Reject(400, err.Error())
		}
		params.NewScopes = new(joinScopes(scopes))
	}
	if v, ok := body["expiresAt"]; ok {
		ms, valid := usertime.GrantDeadline(v, params.NowMs)
		if !valid {
			return nil, httpapi.Reject(400, "請設定未來的到期時間")
		}
		params.NewExpiry = &ms
	}
	if params.NewExpiry == nil && params.NewScopes == nil {
		return nil, httpapi.Reject(400, "請提供權限或到期時間")
	}
	row, err := dbq.New(s.d.Store.Pool).ApiTokenEdit(r.Context(), params)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, httpapi.Reject(404, "找不到此 API Token")
	}
	if err != nil {
		return nil, err
	}
	s.d.Audit.SensitiveAction(r, id, "api_token_update", "success", auditMetadata{row.ID, row.Name, row.Scopes})
	return httpapi.JSON(200, map[string]any{"token": summarize(dbq.ApiTokenListRow(row), params.NowMs)})
}

func (s *Service) revokeToken(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	now := s.d.NowMS()
	// 一句 UPDATE 同時檢查與寫入，同時撤銷時只有一個請求會成功。資料列保留下來供稽核。
	revoked, err := dbq.New(s.d.Store.Pool).ApiTokenRevoke(r.Context(), dbq.ApiTokenRevokeParams{
		NowMs: now, ID: r.PathValue("id"), UserID: id.OwnerID,
	})
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, httpapi.Reject(http.StatusNotFound, "找不到此 API Token")
	}
	if err != nil {
		return nil, err
	}
	token := summarize(dbq.ApiTokenListRow(revoked), now)
	s.d.Audit.SensitiveAction(r, id, "api_token_revoke", "", auditMetadata{token.ID, token.Name, joinScopes(token.Scopes)})
	return httpapi.JSON(http.StatusOK, struct {
		Success bool    `json:"success"`
		Token   summary `json:"token"`
	}{true, token})
}

func (s *Service) me(r *http.Request, token Token) (*httpapi.Response, error) {
	user, err := dbq.New(s.d.Store.Pool).ApiTokenUser(r.Context(), token.UserID)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, Reject(http.StatusNotFound, "NotFound", "使用者不存在")
	}
	if err != nil {
		return nil, err
	}
	type person struct {
		ID          string  `json:"id"`
		Email       string  `json:"email"`
		DisplayName *string `json:"displayName"`
		Timezone    string  `json:"timezone"`
	}
	type credential struct {
		ID     string  `json:"id"`
		Name   string  `json:"name"`
		Scopes []Scope `json:"scopes"`
	}
	body := struct {
		User  person     `json:"user"`
		Token credential `json:"token"`
	}{person{ID: user.ID, Email: user.Email, Timezone: usertime.Taipei}, credential{token.ID, token.Name, token.Scopes}}
	if user.DisplayName != "" {
		body.User.DisplayName = &user.DisplayName
	}
	if user.Timezone != nil {
		body.User.Timezone = cmp.Or(*user.Timezone, usertime.Taipei)
	}
	return JSON(http.StatusOK, body)
}
