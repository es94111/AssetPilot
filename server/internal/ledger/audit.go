package ledger

import (
	"context"
	"encoding/json/jsontext"
	"encoding/json/v2"
	"errors"
	"net/http"
	"strings"
	"time"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/store"
)

const auditTimeout = 5 * time.Second

// AuditEntry 是一筆 ledger_audit_log。ActorID 是操作的人，不是資料擁有者。
type AuditEntry struct {
	LedgerID     string
	ActorID      string
	ActorEmail   string
	ActorRole    auth.Role
	Action       string
	ResourceType string
	ResourceID   string
	Result       string
	IPAddress    string
	UserAgent    string
	// Metadata 會轉成 JSON，nil 存成 {}。要和 Node 的欄位順序相同時用 struct，map 會依名稱排序。
	Metadata any
}

// WriteAudit 對應 writeLedgerAudit。db 可以是連線池或交易；寫入失敗會回傳錯誤，
// 和 audit 套件只留紀錄的作法不同。
// 帳本已經刪除時回傳 store.ErrLedgerGone。
func WriteAudit(ctx context.Context, db dbq.DBTX, nowMS int64, e AuditEntry) error {
	metadata := []byte("{}")
	if e.Metadata != nil {
		var err error
		if metadata, err = json.Marshal(e.Metadata, jsontext.AllowInvalidUTF8(true), json.Deterministic(true)); err != nil {
			return err
		}
	}
	err := dbq.New(db).LedgerInsertAudit(ctx, dbq.LedgerInsertAuditParams{
		ID: ids.New(), LedgerID: e.LedgerID,
		ActorUserID: e.ActorID, ActorEmail: e.ActorEmail, ActorRole: string(e.ActorRole),
		Action: e.Action, ResourceType: e.ResourceType, ResourceID: e.ResourceID, Result: e.Result,
		IpAddress: e.IPAddress, UserAgent: e.UserAgent, Metadata: string(metadata), CreatedAt: nowMS,
	})
	if store.IsMissingParent(err) { // 只有 ledger_id 一個外鍵
		return store.ErrLedgerGone
	}
	return err
}

// Audit 實作 access.Ledgers，由 Guard.LedgerWrite 在處理完請求後呼叫。
//
// 處理期間帳本剛好被刪除時，操作紀錄也一起刪除了，不影響原本的回應。
func (s *Service) Audit(ctx context.Context, r *http.Request, id auth.Identity, result string) error {
	err := s.auditRequest(ctx, r, id.Ledger.ID, id, id.Ledger.Role, result)
	if errors.Is(err, store.ErrLedgerGone) {
		return nil
	}
	return err
}

// AuditClient 記錄 API Token 與 AI 工具寫入共用帳本，包含失敗與被拒絕的，擁有者在帳本管理頁才看得到。
// e 只要填操作的人、內容與結果，其他由這裡補上。個人帳本不記。
// r 是使用者自己的程式送來的請求，記下來源；AI 工具的來源只會是 AI 公司的伺服器，傳 nil。
//
// 資料可能已經寫入，所以稽核失敗只留在伺服器紀錄，不讓用戶端以為沒有成功而重送。
func (s *Service) AuditClient(ctx context.Context, r *http.Request, scope Scope, e AuditEntry) {
	if !scope.Shared {
		return
	}
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), auditTimeout)
	defer cancel()
	email, err := dbq.New(s.store.Pool).LedgerUserEmail(ctx, e.ActorID)
	if err == nil {
		e.LedgerID, e.ActorEmail, e.ActorRole = scope.LedgerID, email, scope.Role
		if r != nil {
			e.IPAddress, e.UserAgent = forwardedFor(r), httpapi.Header(r.Header, "User-Agent")
		}
		err = WriteAudit(ctx, s.store.Pool, s.now().UnixMilli(), e)
	}
	if err != nil && !errors.Is(err, store.ErrLedgerGone) {
		s.log.Error("帳本稽核寫入失敗", "event", "ledger_audit_failed", "ledgerId", scope.LedgerID, "userId", e.ActorID, "action", e.Action, "err", err)
	}
}

// Describe 用請求的方法與路徑說明操作：/api/transactions/abc 的對象是 transactions 的 abc。
func Describe(r *http.Request) (action, resourceType, resourceID string) {
	path := requestPath(r)
	segments := strings.FieldsFunc(strings.TrimPrefix(strings.TrimPrefix(path, "/api/v1/ledger/"), "/api/v1"), func(c rune) bool { return c == '/' })
	if len(segments) > 0 && segments[0] == "api" {
		segments = segments[1:]
	}
	segments = append(segments, "", "") // 路徑較短時留空字串
	return strings.ToUpper(r.Method) + " " + path, segments[0], segments[1]
}

// auditRequest 對應 lib/ledgerContext.ts 的 auditRequest。
func (s *Service) auditRequest(ctx context.Context, r *http.Request, ledgerID string, id auth.Identity, role auth.Role, result string) error {
	action, resourceType, resourceID := Describe(r)
	return WriteAudit(ctx, s.store.Pool, s.now().UnixMilli(), AuditEntry{
		LedgerID: ledgerID, ActorID: id.ActorID, ActorEmail: id.Email, ActorRole: role,
		Action: action, ResourceType: resourceType, ResourceID: resourceID, Result: result,
		IPAddress: forwardedFor(r),
		// 這裡存原文，不像登入紀錄會附上裝置識別碼和截字。
		UserAgent: httpapi.Header(r.Header, "User-Agent"),
	})
}
