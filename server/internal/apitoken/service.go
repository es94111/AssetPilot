package apitoken

import (
	"context"
	"errors"
	"net/http"
	"strings"
	"sync/atomic"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/ledger"
)

// Token 是通過驗證的權杖，不含權杖原文。
type Token struct {
	ID     string
	UserID string // 權杖所屬的使用者。共用帳本的資料要用 ledger.Scope.OwnerID 查
	Name   string
	Scopes []Scope
}

// Identity 是權杖所屬使用者的身分，給操作稽核等需要 auth.Identity 的函式使用。
// 與 Node 相同，不帶管理員身分。
func (t Token) Identity() auth.Identity { return auth.Identity{OwnerID: t.UserID, ActorID: t.UserID} }

// Hold 在寫入的交易裡鎖住使用者，再確認一次權杖還沒撤銷，用途和 auth.HoldLogin 相同。
// 會新增長期設定（例如 Webhook）的端點要呼叫，復原前送出的請求才不會在復原後又加回來。
func (t Token) Hold(ctx context.Context, tx pgx.Tx) error {
	if err := auth.HoldUser(ctx, tx, t.UserID); err != nil {
		return err
	}
	live, err := dbq.New(tx).ApiTokenLive(ctx, t.ID)
	if err == nil && !live {
		return unauthorized(msgInvalidToken)
	}
	return err
}

// Handler 是通過權杖檢查的處理函式。
type Handler func(*http.Request, Token) (*httpapi.Response, error)

// LedgerHandler 另外收到這次請求選定的帳本。
type LedgerHandler func(*http.Request, Token, ledger.Scope) (*httpapi.Response, error)

// Service 驗證 API Token，整個程式共用一份，用 From 取得。
type Service struct {
	d        *core.Deps
	limits   *httpapi.APILimits
	drain    atomic.Pointer[func(context.Context) error]
	cooldown *httpapi.Cooldown
}

// 不說明是不存在、已撤銷、已過期還是帳號停用。
const msgInvalidToken = "API Token 無效、已過期或已撤銷"

// drainCooldown 對應 DRAIN_COOLDOWN_MS。
const drainCooldown = 15 * time.Second

// From 回傳共用的 Service。
func From(d *core.Deps) *Service {
	return core.Shared(d, func(d *core.Deps) *Service {
		return &Service{d: d, limits: Limits(d), cooldown: httpapi.NewCooldown(drainCooldown, 1)}
	})
}

// Limits 回傳整個程式共用的 /api/v1 額度。Guard 已經會計算額度，不要重複呼叫 Check。
func Limits(d *core.Deps) *httpapi.APILimits { return sharedLimits(d, httpapi.DefaultAPIRules()) }

type limits struct{ *httpapi.APILimits }

func sharedLimits(d *core.Deps, rules httpapi.APIRules) *httpapi.APILimits {
	return core.Shared(d, func(*core.Deps) *limits { return &limits{httpapi.NewAPILimits(rules)} }).APILimits
}

// OnRequest 掛上 Webhook 投遞，對應 drainDeliveriesOnce。通過檢查的請求每 15 秒最多觸發一次，
// fn 在背景執行，失敗只寫紀錄。沒掛上時不做事。要不要由 Go 投遞由 fn 自己判斷。
func (s *Service) OnRequest(fn func(context.Context) error) { s.drain.Store(&fn) }

func (s *Service) drainOnce() {
	if fn := s.drain.Load(); fn != nil && s.cooldown.TryAcquire("", s.d.Now()) {
		s.d.Tasks.Go("webhook-drain", *fn)
	}
}

// Guard 對應 requireApiToken：通過所有檢查才執行 h。沒有指定 scopes 代表任一有效權杖都可以。
//
// 寫入共用帳本時留下帳本稽核，和網頁的 access.Guard.LedgerWrite 相同。
func (s *Service) Guard(h Handler, scopes ...Scope) httpapi.Handler {
	return func(r *http.Request) (*httpapi.Response, error) {
		token, err := s.Require(r, scopes...)
		if err != nil {
			return nil, err
		}
		var write attempt
		r = r.WithContext(context.WithValue(r.Context(), attemptKey{}, &write))
		resp, err := httpapi.Call(func(r *http.Request) (*httpapi.Response, error) { return h(r, token) }, r)
		if write.scope.Shared {
			entry := ledger.AuditEntry{ActorID: token.UserID, Result: "failed"}
			entry.Action, entry.ResourceType, entry.ResourceID = ledger.Describe(r)
			switch {
			case write.readOnly:
				entry.Result = "denied_read_only"
			case err == nil && resp != nil && resp.Status < http.StatusBadRequest:
				entry.Result = "success"
			}
			s.d.Ledger.AuditClient(r.Context(), r, write.scope, entry)
		}
		return resp, err
	}
}

// attempt 是這次請求要寫入的帳本，由 Ledger 填，Guard 寫稽核時使用。readOnly 代表唯讀成員，已經拒絕。
type attempt struct {
	scope    ledger.Scope
	readOnly bool
}

type attemptKey struct{}

// LedgerGuard 接著用標頭或網址選定帳本，再執行 h。scopes 含寫入權限時，唯讀成員會被拒絕。
// 帳本要從本文決定，或選帳本之前還有其他檢查時，改用 Guard 加 Ledger。
func (s *Service) LedgerGuard(h LedgerHandler, scopes ...Scope) httpapi.Handler {
	return s.Guard(func(r *http.Request, token Token) (*httpapi.Response, error) {
		scope, err := s.Ledger(r, token, nil, httpapi.IsWriteScope(string(limitScope(scopes))))
		if err != nil {
			return nil, err
		}
		return h(r, token, scope)
	}, scopes...)
}

// Ledger 選定這次請求的帳本並檢查角色，錯誤可以直接傳回。body 沒有讀取時傳 nil。
func (s *Service) Ledger(r *http.Request, token Token, body jsin.Body, write bool) (ledger.Scope, error) {
	scope, err := s.d.Ledger.ResolveScope(r.Context(), token.UserID, RequestedLedgerID(r, body), write)
	readOnly := errors.Is(err, ledger.ErrReadOnly)
	if a, ok := r.Context().Value(attemptKey{}).(*attempt); ok && write && (err == nil || readOnly) {
		*a = attempt{scope, readOnly}
	}
	return scope, LedgerError(err)
}

// Require 對應 requireApiToken，平常用 Guard 包裝即可。順序不能改：
// 來源 IP 額度 → 權杖（含停用帳號）→ 權限範圍 → 權杖額度。
// 亂猜權杖會消耗來源額度；缺少權限的請求不消耗權杖額度。
func (s *Service) Require(r *http.Request, scopes ...Scope) (Token, error) {
	if s.d.Access != nil && s.d.Access.Ready != nil {
		if err := s.d.Access.Ready(); err != nil {
			return Token{}, err
		}
	}
	if d := s.limits.CheckIP(s.d.ClientIP(r), s.d.Now()); !d.Allowed {
		return Token{}, rateLimited(d)
	}
	plaintext := bearer(r)
	if plaintext == "" {
		return Token{}, unauthorized("請以 Authorization: Bearer <API Token> 呼叫")
	}
	token, ok, err := s.verify(r.Context(), plaintext)
	if err != nil {
		return Token{}, err
	}
	if !ok {
		return Token{}, unauthorized(msgInvalidToken)
	}
	for _, scope := range scopes {
		if !HasScope(token.Scopes, scope) {
			return Token{}, Reject(http.StatusForbidden, "InsufficientScope", "此 API Token 缺少必要權限範圍："+string(scope))
		}
	}
	if d := s.limits.CheckToken(token.ID, string(limitScope(scopes)), s.d.Now()); !d.Allowed {
		return Token{}, rateLimited(d)
	}
	s.drainOnce()
	return token, nil
}

// limitScope 決定使用哪一種額度：只要有一個寫入權限就用寫入額度。
func limitScope(scopes []Scope) Scope {
	for _, scope := range scopes {
		if httpapi.IsWriteScope(string(scope)) {
			return scope
		}
	}
	return TransactionsRead
}

// bearer 對應 extractBearerToken，Bearer 區分大小寫。
func bearer(r *http.Request) string {
	if len(r.Header.Values("Authorization")) != 1 {
		return ""
	}
	token, ok := strings.CutPrefix(httpapi.Header(r.Header, "Authorization"), "Bearer ")
	if !ok {
		return ""
	}
	return jsin.Trim(token)
}

func unauthorized(message string) error {
	resp, err := JSON(http.StatusUnauthorized, failure{message, "Unauthorized"})
	if err != nil {
		return err
	}
	resp.Header.Set("WWW-Authenticate", "Bearer")
	return &httpapi.RejectError{Response: resp}
}

func rateLimited(d httpapi.Decision) error {
	resp, err := JSON(http.StatusTooManyRequests, failure{"請求過於頻繁，請稍後再試", "RateLimited"})
	if err != nil {
		return err
	}
	for name, values := range d.Headers() {
		resp.Header[name] = values
	}
	return &httpapi.RejectError{Response: resp}
}
