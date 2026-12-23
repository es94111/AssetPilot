package ledger

import (
	"context"
	"encoding/json/jsontext"
	"encoding/json/v2"
	"net/http"
	"strings"
	"time"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/textx"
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
func WriteAudit(ctx context.Context, db dbq.DBTX, nowMS int64, e AuditEntry) error {
	metadata := []byte("{}")
	if e.Metadata != nil {
		var err error
		if metadata, err = json.Marshal(e.Metadata, jsontext.AllowInvalidUTF8(true), json.Deterministic(true)); err != nil {
			return err
		}
	}
	return dbq.New(db).LedgerInsertAudit(ctx, dbq.LedgerInsertAuditParams{
		ID: ids.New(), LedgerID: e.LedgerID,
		ActorUserID: e.ActorID, ActorEmail: e.ActorEmail, ActorRole: string(e.ActorRole),
		Action: e.Action, ResourceType: e.ResourceType, ResourceID: e.ResourceID, Result: e.Result,
		IpAddress: e.IPAddress, UserAgent: e.UserAgent, Metadata: string(metadata), CreatedAt: nowMS,
	})
}

// Audit 實作 access.Ledgers，由 Guard.LedgerWrite 在處理完請求後呼叫。
func (s *Service) Audit(ctx context.Context, r *http.Request, id auth.Identity, result string) error {
	return s.auditRequest(ctx, r, id.Ledger.ID, id, id.Ledger.Role, result)
}

// auditRequest 對應 lib/ledgerContext.ts 的 auditRequest。
func (s *Service) auditRequest(ctx context.Context, r *http.Request, ledgerID string, id auth.Identity, role auth.Role, result string) error {
	path := requestPath(r)
	segments := strings.FieldsFunc(path, func(c rune) bool { return c == '/' })
	segments = append(segments, "", "", "") // 路徑較短時留空字串
	return WriteAudit(ctx, s.store.Pool, s.now().UnixMilli(), AuditEntry{
		LedgerID: ledgerID, ActorID: id.ActorID, ActorEmail: id.Email, ActorRole: role,
		Action:       strings.ToUpper(r.Method) + " " + path,
		ResourceType: segments[1], ResourceID: segments[2], Result: result,
		IPAddress: forwardedFor(r),
		// 這裡存原文，不像登入紀錄會附上裝置識別碼和截字。重複的 User-Agent Node 只留第一個。
		UserAgent: textx.FromLatin1(r.Header.Get("User-Agent")),
	})
}
