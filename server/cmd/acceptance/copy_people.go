package main

import (
	"bytes"
	"context"
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"net/url"
	"slices"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/keyring"
)

// person 是一位使用者。報告只用 n，依建立帳號的先後編號。
type person struct {
	n       int
	id      string
	active  bool
	super   bool
	version int64
	session string
	ledgers []ledgerRef
}

type ledgerRef struct {
	n      int // 共用帳本的編號，個人帳本是 0
	id     string
	owner  string
	role   string
	shared bool
}

func (l ledgerRef) label() string {
	if !l.shared {
		return "個人帳本"
	}
	return fmt.Sprintf("共用帳本 %d", l.n)
}

func collect[T any](r *copyRun, name, sql string, args ...any) []T {
	rows, err := r.db(name).Pool.Query(r.ctx, sql, args...)
	r.must(err, "讀取副本")
	out, err := pgx.CollectRows(rows, pgx.RowToStructByPos[T])
	if err != nil {
		r.fail("讀取副本失敗") // 錯誤訊息可能帶有內容
	}
	return out
}

func (r *copyRun) exec(name, sql string, args ...any) {
	if _, err := r.db(name).Pool.Exec(r.ctx, sql, args...); err != nil {
		r.fail("寫入副本失敗")
	}
}

func (r *copyRun) loadPeople() []*person {
	type row struct {
		ID      string
		Active  bool
		Super   bool
		Version int64
	}
	var out []*person
	for i, u := range collect[row](r, dbOld, `SELECT id, coalesce(is_active, 1) = 1, coalesce(is_admin, 0) = 1 AND coalesce(admin_role, 'super') = 'super', coalesce(token_version, 0)
		FROM users ORDER BY created_at, id`) {
		out = append(out, &person{n: i + 1, id: u.ID, active: u.Active, super: u.Super, version: u.Version})
	}
	type member struct{ User, Ledger, Owner, Role string }
	numbers := map[string]int{}
	for _, m := range collect[member](r, dbOld, `SELECT m.user_id, l.id, l.data_owner_id, m.role FROM ledger_members m JOIN financial_ledgers l ON l.id = m.ledger_id
		WHERE l.is_shared = 1 ORDER BY l.created_at, l.id, m.user_id`) {
		if numbers[m.Ledger] == 0 {
			numbers[m.Ledger] = len(numbers) + 1
		}
		for _, p := range out {
			if p.id == m.User {
				p.ledgers = append(p.ledgers, ledgerRef{numbers[m.Ledger], m.Ledger, m.Owner, m.Role, true})
			}
		}
	}
	for _, p := range out {
		p.ledgers = append([]ledgerRef{{owner: p.id, role: "owner"}}, p.ledgers...)
	}
	r.report.people = len(out)
	return out
}

func (r *copyRun) active() *person {
	i := slices.IndexFunc(r.people, func(p *person) bool { return p.active })
	r.check(i >= 0, "沒有任何啟用中的使用者")
	return r.people[i]
}

func (r *copyRun) ring() *keyring.DB {
	return keyring.NewDB(keyring.Options{Store: r.db(dbOld), Env: r.env, Now: time.Now, HTTP: http.DefaultClient, Log: slog.New(slog.DiscardHandler)})
}

// jwtKey 是一把可以簽發登入的金鑰，kid 是空字串代表啟用金鑰環以前的那一把。
type jwtKey struct {
	kid    string
	secret []byte
}

func (k jwtKey) Active() (string, []byte, bool) { return k.kid, k.secret, k.kid != "" }
func (k jwtKey) Legacy() ([]byte, error)        { return k.secret, nil }
func (jwtKey) ByID(string) ([]byte, error)      { return nil, errors.New("只用來簽發") }

// jwtKeys 回傳正式環境目前接受的登入金鑰，使用中的在最前面。
func (r *copyRun) jwtKeys(ctx context.Context) []jwtKey {
	ring := r.ring()
	enabled, err := ring.Enabled(ctx)
	r.check(err == nil, "無法讀取金鑰環，KEYRING_ROOT_KEK 可能和資料庫不相符")
	if !enabled {
		return []jwtKey{{"", []byte(r.env.Get("JWT_SECRET"))}}
	}
	active, ok, err := ring.Active(ctx, keyring.PurposeJWT)
	r.check(err == nil && ok, "無法解開登入金鑰，KEYRING_ROOT_KEK 可能和資料庫不相符")
	keys := []jwtKey{{active.KID, active.Secret}}
	type row struct{ KID string }
	for _, k := range collect[row](r, dbOld, "SELECT kid FROM keyring_keys WHERE purpose = 'jwt' AND status = 'previous' ORDER BY created_at DESC") {
		if key, err := ring.ByID(ctx, keyring.PurposeJWT, k.KID); err == nil {
			keys = append(keys, jwtKey{key.KID, key.Secret})
		}
	}
	if legacy, err := ring.Legacy(ctx, keyring.PurposeJWT); err == nil && len(legacy) == 1 {
		keys = append(keys, jwtKey{"", legacy[0].Secret})
	}
	return keys
}

// standIn 是替身權杖。資料庫只存權杖的雜湊，原本的權杖沒有人知道，所以在副本裡把雜湊換成測試用權杖的，
// 其他欄位（權限、期限、擁有者）都不動，再確認兩個版本都接受。替身在正式環境無效。
type standIn struct {
	user                           int
	token                          string
	client, secret, auth, resource string // MCP OAuth 換發權杖時使用
}

func randomToken(prefix string) string {
	b := make([]byte, 32)
	_, _ = rand.Read(b)
	return prefix + base64.RawURLEncoding.EncodeToString(b)
}

func (r *copyRun) number(userID string) int {
	for _, p := range r.people {
		if p.id == userID {
			return p.n
		}
	}
	return 0
}

const day = 24 * time.Hour

func (r *copyRun) issueStandIns() {
	keys, now := r.jwtKeys(r.ctx), time.Now()
	r.replaceSessions(keys, now)
	for _, p := range r.people {
		id := "copy-" + random(8)
		token, err := auth.Sign(keys[0], auth.Claims{UserID: p.id, TokenVersion: p.version, SessionID: id}, day, now)
		r.must(err, "簽發測試登入")
		p.session = token
		r.exec(dbOld, `INSERT INTO login_sessions (id, user_id, token_hash, device_name, ip_address, user_agent, login_at, last_seen_at, expires_at, revoked_at, device_id)
			VALUES ($1, $2, $3, 'acceptance', '', '', $4, $4, $5, 0, '')`, id, p.id, auth.HashToken(token), now.UnixMilli(), now.Add(day).UnixMilli())
	}
	// 沒有個人設定的使用者第一次讀取時，兩個版本都會補上，先補好才能比較。
	r.exec(dbOld, "INSERT INTO user_settings (user_id, updated_at) SELECT id, $1 FROM users WHERE id NOT IN (SELECT user_id FROM user_settings)", now.UnixMilli())
	const usable = "coalesce(t.revoked_at, 0) = 0 AND (coalesce(t.expires_at, 0) = 0 OR t.expires_at > $1) AND coalesce(u.is_active, 1) = 1"
	r.replaceTokens("API Token", "ap_api_", "api_tokens", usable, now)
	r.replaceTokens("MCP 憑證", "ap_mcp_", "mcp_credentials", usable, now)
	r.replaceTokens("MCP 授權", "ap_mcp_oauth_access_", "mcp_oauth_tokens", usable+" AND t.token_type = 'access'", now)
	r.replaceRefresh(usable, now)
}

func (r *copyRun) replaceTokens(kind, prefix, table, where string, now time.Time) {
	type row struct{ Hash, User string }
	for _, t := range collect[row](r, dbOld, "SELECT t.token_hash, t.user_id FROM "+table+" t JOIN users u ON u.id = t.user_id WHERE "+where, now.UnixMilli()) {
		s := standIn{user: r.number(t.User), token: randomToken(prefix)}
		r.exec(dbOld, "UPDATE "+table+" SET token_hash = $1 WHERE token_hash = $2", auth.HashToken(s.token), t.Hash)
		r.replaced[kind] = append(r.replaced[kind], s)
	}
}

// replaceRefresh 處理長期有效的換發權杖。備份裡的存取權杖通常已經過期，AI 工具會用這個換新的。
func (r *copyRun) replaceRefresh(usable string, now time.Time) {
	secrets := map[string]string{}
	type row struct{ Hash, User, Client, Auth, Resource string }
	for _, t := range collect[row](r, dbOld, `SELECT t.token_hash, t.user_id, t.client_id, coalesce(c.token_endpoint_auth_method, ''), t.resource
		FROM mcp_oauth_tokens t JOIN users u ON u.id = t.user_id LEFT JOIN mcp_oauth_clients c ON c.client_id = t.client_id
		WHERE `+usable+" AND t.token_type = 'refresh'", now.UnixMilli()) {
		s := standIn{user: r.number(t.User), token: randomToken("ap_mcp_oauth_refresh_"), client: t.Client, auth: t.Auth, resource: t.Resource}
		if t.Auth == "client_secret_post" || t.Auth == "client_secret_basic" {
			if secrets[t.Client] == "" {
				secrets[t.Client] = randomToken("ap_mcp_client_secret_")
				r.exec(dbOld, "UPDATE mcp_oauth_clients SET client_secret_hash = $1 WHERE client_id = $2", auth.HashToken(secrets[t.Client]), t.Client)
			}
			s.secret = secrets[t.Client]
		}
		r.exec(dbOld, "UPDATE mcp_oauth_tokens SET token_hash = $1 WHERE token_hash = $2", auth.HashToken(s.token), t.Hash)
		r.replaced["MCP 換發"] = append(r.replaced["MCP 換發"], s)
	}
}

// replaceSessions 先核對登入金鑰，再把每個有效的登入換成替身。
func (r *copyRun) replaceSessions(keys []jwtKey, now time.Time) {
	type row struct {
		ID, User, Hash string
		Login, Expires int64
		Version        int64
	}
	rows := collect[row](r, dbOld, `SELECT s.id, s.user_id, s.token_hash, s.login_at, coalesce(s.expires_at, 0), coalesce(u.token_version, 0)
		FROM login_sessions s JOIN users u ON u.id = s.user_id WHERE coalesce(s.revoked_at, 0) = 0 AND s.expires_at > $1 AND coalesce(u.is_active, 1) = 1 ORDER BY s.login_at DESC`, now.UnixMilli())
	matched := 0
	for i, s := range rows {
		if slices.ContainsFunc(keys, func(k jwtKey) bool { return k.signed(s.User, s.Version, s.ID, s.Login, s.Expires, s.Hash) }) {
			matched++
		}
		token, err := auth.Sign(keys[i%len(keys)], auth.Claims{UserID: s.User, TokenVersion: s.Version, SessionID: s.ID}, time.UnixMilli(s.Expires).Sub(now), now)
		r.must(err, "簽發測試登入")
		r.exec(dbOld, "UPDATE login_sessions SET token_hash = $1, last_seen_at = greatest(last_seen_at, $3) WHERE id = $2", auth.HashToken(token), s.ID, now.Add(-day).UnixMilli())
		r.replaced["登入"] = append(r.replaced["登入"], standIn{user: r.number(s.User), token: token})
	}
	switch {
	case len(rows) == 0:
		r.report.note("備份裡沒有仍然有效的登入，無法核對 JWT_SECRET 是不是正式環境的那一把")
	case matched == 0:
		r.report.problem("登入金鑰", fmt.Sprintf("%d 個有效的登入都不是用設定檔裡的金鑰簽發。JWT_SECRET 或 KEYRING_ROOT_KEK 可能不是正式環境的那一把，換版後所有人都要重新登入", len(rows)))
	default:
		r.report.pass("登入金鑰", fmt.Sprintf("設定檔的金鑰和正式環境相同（%d 個有效的登入中，%d 個核對相符）", len(rows), matched))
	}
}

// signed 判斷一個登入是不是用這把金鑰簽發：依資料列重算權杖的雜湊來比對。算出來的內容不保存，也不送出。
func (k jwtKey) signed(user string, version int64, session string, login, expires int64, hash string) bool {
	encode := base64.RawURLEncoding.EncodeToString
	header := `{"alg":"HS256","typ":"JWT"}`
	if k.kid != "" {
		header = fmt.Sprintf(`{"alg":"HS256","typ":"JWT","kid":%q}`, k.kid)
	}
	for issued := login/1000 - 2; issued <= login/1000+1; issued++ {
		payload := fmt.Sprintf(`{"userId":%q,"tokenVersion":%d,"sessionId":%q,"iat":%d,"exp":%d}`, user, version, session, issued, expires/1000)
		text := encode([]byte(header)) + "." + encode([]byte(payload))
		mac := hmac.New(sha256.New, k.secret)
		mac.Write([]byte(text))
		if auth.HashToken(text+"."+encode(mac.Sum(nil))) == hash {
			return true
		}
	}
	return false
}

// checkStandIns 確認每一種既有的憑證在兩個版本都能用。
func (r *copyRun) checkStandIns() {
	bearer := func(s standIn) map[string]string {
		return map[string]string{"Authorization": "Bearer " + s.token, "Origin": "", "Accept": "application/json, text/event-stream"}
	}
	mcp := func(at *site, s standIn) string {
		tools, status := at.mcpTools(bearer(s))
		return fmt.Sprintf("狀態 %d，%d 個工具", status, tools)
	}
	checks := []struct {
		kind, good string
		use        func(*site, standIn) string
	}{
		{"登入", "狀態 200", func(at *site, s standIn) string {
			resp, err := at.call("GET", "/api/auth/me", "", nil, map[string]string{"Cookie": "authToken=" + s.token})
			r.must(err, "檢查登入")
			return fmt.Sprintf("狀態 %d", resp.status)
		}},
		{"API Token", "狀態 200", func(at *site, s standIn) string {
			resp, err := at.call("GET", "/api/v1/me", "", nil, bearer(s))
			r.must(err, "檢查 API Token")
			return fmt.Sprintf("狀態 %d", resp.status)
		}},
		{"MCP 憑證", "", mcp},
		{"MCP 授權", "", mcp},
		{"MCP 換發", "狀態 200", func(at *site, s standIn) string {
			form := url.Values{"grant_type": {"refresh_token"}, "refresh_token": {s.token}, "client_id": {s.client}, "resource": {s.resource}}
			headers := map[string]string{"Origin": ""}
			if s.auth == "client_secret_basic" {
				form.Del("client_id")
				headers["Authorization"] = "Basic " + base64.StdEncoding.EncodeToString([]byte(url.QueryEscape(s.client)+":"+url.QueryEscape(s.secret)))
			} else if s.secret != "" {
				form.Set("client_secret", s.secret)
			}
			resp, err := at.call("POST", "/api/oauth/token", "application/x-www-form-urlencoded", strings.NewReader(form.Encode()), headers)
			r.must(err, "檢查 MCP 換發")
			return fmt.Sprintf("狀態 %d", resp.status)
		}},
	}
	for _, c := range checks {
		all := r.replaced[c.kind]
		skipped, bad := 0, 0
		for _, s := range all {
			if s.auth == "private_key_jwt" || c.kind == "MCP 換發" && s.auth == "" {
				skipped++ // 要用戶端自己的私鑰，或要連到用戶端的網站，隔離環境做不到
				continue
			}
			before, after := c.use(r.old, s), c.use(r.new, s)
			if before != after || c.good != "" && after != c.good || strings.HasSuffix(after, " 0 個工具") {
				bad++
				r.report.problem("既有憑證", fmt.Sprintf("使用者 %d 的%s：v6 %s，v7 %s", s.user, c.kind, before, after))
			}
		}
		switch {
		case len(all) == 0:
			r.report.note("備份裡沒有有效的%s，這一項沒有檢查到", c.kind)
		case bad == 0:
			r.report.pass("既有憑證", fmt.Sprintf("%s：%d 個都能在 v7 繼續使用", c.kind, len(all)-skipped))
		}
		if skipped > 0 {
			r.report.note("%s有 %d 個要用戶端自己的私鑰或網站才能換發，沒有檢查", c.kind, skipped)
		}
	}
}

// mcpTools 完成初始化並列出工具，回傳工具數量與最後的狀態碼。
func (s *site) mcpTools(headers map[string]string) (int, int) {
	ask := func(body string) (reply, []byte) {
		resp, err := s.call("POST", "/api/mcp", "application/json", strings.NewReader(body), headers)
		s.r.must(err, "連到 MCP")
		content := resp.body
		if _, data, ok := bytes.Cut(content, []byte("data: ")); ok { // 可能用事件串流回應
			content, _, _ = bytes.Cut(data, []byte("\n"))
		}
		return resp, content
	}
	resp, _ := ask(`{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"acceptance","version":"1"}}}`)
	if resp.status != 200 {
		return 0, resp.status
	}
	resp, content := ask(`{"jsonrpc":"2.0","id":2,"method":"tools/list"}`)
	var out struct {
		Result struct {
			Tools []struct{} `json:"tools"`
		} `json:"result"`
	}
	_ = json.Unmarshal(content, &out)
	return len(out.Result.Tools), resp.status
}
