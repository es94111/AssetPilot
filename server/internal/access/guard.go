// Package access 是所有 API 的登入與權限入口，對應 lib/apiHelpers.ts 的
// requireAuth、requireAdmin、requireSuperAdmin，以及 lib/ledgerContext.ts 的
// withLedgerWriteAudit。領域套件只使用 Guard，不自己檢查 Cookie 或帳本。
package access

import (
	"context"
	"net/http"
	"time"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
)

// Handler 是已經通過登入檢查的處理函式。
type Handler func(*http.Request, auth.Identity) (*httpapi.Response, error)

// Authenticator 由 auth 套件實作。
type Authenticator interface {
	// Authenticate 依序檢查 Cookie、請求來源、JWT、帳號狀態和登入紀錄。
	// 不通過時回傳 httpapi.RejectError。此時 OwnerID 和 ActorID 都是登入者。
	Authenticate(*http.Request) (auth.Identity, error)
	// CheckAdmin 依序檢查管理員身分、IP 允許清單、唯讀管理員不可寫入。
	// super 為 true 時另外要求超級管理員。
	CheckAdmin(r *http.Request, id auth.Identity, super bool) error
}

// Ledgers 由 ledger 套件實作。
type Ledgers interface {
	// IsDataPath 對應 isLedgerDataPath。
	IsDataPath(path string) bool
	// PersonalJobs 回答這次請求要不要替登入者處理個人的固定收支，
	// 對應 requireAuth 裡的 processPersonalRecurring。
	PersonalJobs(*http.Request, auth.Identity) (bool, error)
	// Resolve 對應 applyLedgerContext：選定帳本、檢查角色，把 OwnerID 換成資料擁有者。
	// 唯讀成員寫入時，先留下 denied_read_only 稽核再拒絕。
	// automatic 為 true 時，也觸發共用帳本的 LedgerRecurring 與 LedgerStockRecurring。
	Resolve(r *http.Request, id auth.Identity, automatic bool) (auth.Identity, error)
	// Audit 寫入一筆 ledger_audit_log，result 是 success 或 failed。
	Audit(ctx context.Context, r *http.Request, id auth.Identity, result string) error
}

// LedgerActor 是觸發共用帳本自動工作的人，寫稽核用。
type LedgerActor struct {
	LedgerID string
	ActorID  string
	Email    string
	Role     auth.Role
}

// Hooks 是已登入的請求順便執行的工作。沒有接上的欄位留 nil，會直接略過。
//
// 呼叫時還在處理請求。Node 會等它做完的工作就直接做，其餘交給 tasks.Group。
// 失敗只寫紀錄，不能讓原本的請求失敗。
type Hooks struct {
	PersonalRecurring      func(ctx context.Context, userID, timezone string)
	PersonalStockRecurring func(ctx context.Context, userID, timezone string)
	LedgerRecurring        func(ctx context.Context, ownerID, timezone string, by LedgerActor)
	LedgerStockRecurring   func(ctx context.Context, ownerID, timezone string, by LedgerActor)
	Maintenance            func(ctx context.Context, actorID, timezone string)
}

type Guard struct {
	Auth    Authenticator
	Ledgers Ledgers
	Hooks   Hooks
	// Ready 在啟動檢查通過以前回傳錯誤。nil 代表不需要檢查。
	Ready func() error
}

type options struct{ automatic bool }

type Option func(*options)

// SkipAutomatic 對應 { skipAutomaticProcessing: true }，用於不可順便寫入資料的端點。
func SkipAutomatic() Option { return func(o *options) { o.automatic = false } }

// Require 對應 requireAuth(request)。平常用 User 或 LedgerWrite 包裝即可，
// 只有要先做其他檢查才驗證登入的端點才直接呼叫。
func (g *Guard) Require(r *http.Request, opts ...Option) (auth.Identity, error) {
	o := options{automatic: true}
	for _, set := range opts {
		set(&o)
	}
	if g.Ready != nil {
		if err := g.Ready(); err != nil {
			return auth.Identity{}, err
		}
	}
	id, err := g.Auth.Authenticate(r)
	if err != nil {
		return auth.Identity{}, err
	}
	ledgerData := g.Ledgers.IsDataPath(r.URL.Path)
	personal := true
	if ledgerData {
		if personal, err = g.Ledgers.PersonalJobs(r, id); err != nil {
			return auth.Identity{}, err
		}
	}
	if o.automatic {
		ctx := r.Context()
		if personal {
			run(ctx, g.Hooks.PersonalRecurring, id)
			run(ctx, g.Hooks.PersonalStockRecurring, id)
		}
		run(ctx, g.Hooks.Maintenance, id)
	}
	if ledgerData {
		return g.Ledgers.Resolve(r, id, o.automatic)
	}
	return id, nil
}

func run(ctx context.Context, hook func(context.Context, string, string), id auth.Identity) {
	if hook != nil {
		hook(ctx, id.ActorID, id.Timezone)
	}
}

// User 要求登入。讀取，以及 Node 沒有用 withLedgerWriteAudit 包住的寫入，用這個。
func (g *Guard) User(h Handler, opts ...Option) httpapi.Handler {
	return func(r *http.Request) (*httpapi.Response, error) {
		id, err := g.Require(r, opts...)
		if err != nil {
			return nil, err
		}
		return h(r, id)
	}
}

// LedgerWrite 對應 withLedgerWriteAudit：處理完先寫帳本稽核，再送出回應。
//
// 狀態碼小於 400 記為 success，其餘（包括錯誤與 panic）記為 failed。
// 沒通過登入或帳本檢查的請求不在這裡留紀錄。
func (g *Guard) LedgerWrite(h Handler, opts ...Option) httpapi.Handler {
	return func(r *http.Request) (*httpapi.Response, error) {
		id, err := g.Require(r, opts...)
		if err != nil {
			return nil, err
		}
		resp, err := httpapi.Call(func(r *http.Request) (*httpapi.Response, error) { return h(r, id) }, r)
		if id.Ledger == nil || readOnly(r.Method) {
			return resp, err
		}
		result := "failed"
		if err == nil && resp != nil && resp.Status < http.StatusBadRequest {
			result = "success"
		}
		// 使用者中途離開時資料可能已經寫入，稽核不能跟著請求一起取消。
		ctx, cancel := context.WithTimeout(context.WithoutCancel(r.Context()), 5*time.Second)
		defer cancel()
		if auditErr := g.Ledgers.Audit(ctx, r, id, result); auditErr != nil {
			return nil, auditErr
		}
		return resp, err
	}
}

// Admin 對應 requireAdmin。
func (g *Guard) Admin(h Handler, opts ...Option) httpapi.Handler { return g.admin(h, false, opts) }

// SuperAdmin 對應 requireSuperAdmin。
func (g *Guard) SuperAdmin(h Handler, opts ...Option) httpapi.Handler { return g.admin(h, true, opts) }

func (g *Guard) admin(h Handler, super bool, opts []Option) httpapi.Handler {
	return g.User(func(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
		if err := g.Auth.CheckAdmin(r, id, super); err != nil {
			return nil, err
		}
		return h(r, id)
	}, opts...)
}

func readOnly(method string) bool {
	return method == http.MethodGet || method == http.MethodHead || method == http.MethodOptions
}
