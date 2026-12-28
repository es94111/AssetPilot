// Package audit 寫入操作稽核（data_operation_audit_log）與產生 CSV，對應 lib/auditHelpers.ts。
// 共用帳本的寫入紀錄在 ledger 套件。
package audit

import (
	"bytes"
	"cmp"
	"context"
	"encoding/json/jsontext"
	"encoding/json/v2"
	"log/slog"
	"net/http"
	"strings"
	"time"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

// allowedMetadata 對應 AUDIT_METADATA_ALLOWED_KEYS，其他欄位會直接丟掉。
// 絕不加入 Token、密鑰、復原碼或帳號明細。
var allowedMetadata = set(
	"rows", "imported", "skipped", "errors", "warnings", "byteSize",
	"dateFrom", "dateTo", "failure_stage", "failure_reason",
	"unknown_columns", "backup_path", "before_restore_path",
	"filename", "filterParams", "format",
	"bucket", "object_key", "endpoint", "region",
	"transaction_id", "attachment_id", "storage", "mime_type",
	"linked_transaction_id",
	"path", "normalizedPath", "next", "reason", "rawUrl", "pattern",
	"target_user_id", "target_email", "was_admin", "is_admin",
	"old_role", "new_role", "changed_fields", "setting", "cert_type",
	"deleted_count", "requested_count", "scope", "log_id", "self",
	"retention_days", "cutoff",
	"mcp_credential_id", "mcp_credential_name", "transaction_summary",
	"repayment_summary_id",
	"api_token_id", "api_token_name", "api_token_scopes",
	"webhook_subscription_id", "webhook_url", "webhook_events",
	"webhook_delivery_id", "webhook_event_type", "webhook_status",
	"reconciliation_session_id", "reconciliation_profile_id",
	"source_format", "source_kind", "statement_total", "ledger_total",
	"matched", "ledger_only", "statement_only", "amount_mismatch",
	"recovery_code_count", "removed_passkey_count", "revoked_session_count", "revoked_api_token_count", "revoked_ai_connection_count",
	"unlinked_google", "unlinked_apple", "disabled_webhook_count", "removed_push_subscription_count",
	"purpose", "rotation_id", "error_code",
	"provider", "status", "source", "fields", "enabled",
	"ledger_name",
	"intervalHours", "retentionDays", "minimumSnapshots", "runId",
)

func set(names ...string) map[string]bool {
	m := make(map[string]bool, len(names))
	for _, name := range names {
		m[name] = true
	}
	return m
}

type Options struct {
	Store *store.Store
	Env   config.Env
	Now   func() time.Time
	Log   *slog.Logger
}

// Writer 寫入操作稽核。寫入失敗只留在伺服器紀錄，不讓原本的操作失敗。
type Writer struct {
	o        Options
	clientIP func(*http.Request) string
}

func New(o Options) *Writer { return &Writer{o: o, clientIP: httpapi.ClientIPFunc(o.Env)} }

// Entry 對應 WriteAuditArgs。Role 空白存成 user，Result 空白存成 success。
type Entry struct {
	UserID    string // 真正操作的人，不是帳本的資料擁有者
	LedgerID  string // 共用帳本的編號，會寫進 metadata 的 ledger_id
	Role      string
	Action    string
	IPAddress string
	UserAgent string
	Result    string
	Admin     bool
	// Metadata 會轉成 JSON，只留下允許的欄位。要和 Node 的欄位順序相同時用 struct，map 會依名稱排序。
	Metadata any
}

// WriteOperation 對應 writeOperationAudit。
//
// 用自己的連線寫入，不在呼叫端的交易裡，請在交易結束後呼叫。
// 使用者中途離開時操作可能已經完成，所以不跟著請求取消。
func (w *Writer) WriteOperation(ctx context.Context, e Entry) {
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), 5*time.Second)
	defer cancel()
	if err := w.write(ctx, e); err != nil {
		w.o.Log.Error("操作稽核寫入失敗", "event", "audit_write_failed",
			"userId", e.UserID, "action", e.Action, "result", e.Result, "err", err)
	}
}

func (w *Writer) write(ctx context.Context, e Entry) error {
	metadata, err := filterMetadata(e.Metadata)
	if err != nil {
		return err
	}
	if e.LedgerID != "" {
		id, err := json.Marshal(e.LedgerID)
		if err != nil {
			return err
		}
		separator := ","
		if metadata == "{}" {
			separator = ""
		}
		metadata = strings.TrimSuffix(metadata, "}") + separator + `"ledger_id":` + string(id) + "}"
	}
	var admin int64
	if e.Admin {
		admin = 1
	}
	return dbq.New(w.o.Store.Pool).AuditInsertOperation(ctx, dbq.AuditInsertOperationParams{
		ID: ids.New(), UserID: e.UserID, Role: cmp.Or(e.Role, "user"), Action: e.Action,
		IpAddress: e.IPAddress, UserAgent: textx.Slice(e.UserAgent, 500),
		At:     w.o.Now().UTC().Format("2006-01-02T15:04:05.000Z"),
		Result: cmp.Or(e.Result, "success"), IsAdminOperation: admin, Metadata: metadata,
	})
}

// SensitiveAction 對應 auditSensitiveAction：自動帶入來源 IP、裝置與角色。
//
// user_id 是操作者（id.ActorID），不是帳本的資料擁有者，在共用帳本才看得出是誰做的。
func (w *Writer) SensitiveAction(r *http.Request, id auth.Identity, action, result string, metadata any) {
	role := "user"
	switch {
	case id.IsSuperAdmin:
		role = "super_admin"
	case id.IsAdmin:
		role = "admin"
	}
	ip, agent := w.Client(r)
	w.WriteOperation(r.Context(), Entry{
		UserID: id.ActorID, LedgerID: id.SharedLedgerID(), Role: role, Action: action, IPAddress: ip, UserAgent: agent,
		Result: result, Admin: id.IsAdmin, Metadata: metadata,
	})
}

// Client 對應 getRequestIpFromHeaders 與 getUserAgentFromHeaders，結果可以直接存進資料庫。
func (w *Writer) Client(r *http.Request) (ip, userAgent string) {
	return w.clientIP(r), httpapi.UserAgent(r.Header)
}

// filterMetadata 只留下允許的欄位，並保留原本的順序。
func filterMetadata(metadata any) (string, error) {
	b, err := json.Marshal(metadata, jsontext.AllowInvalidUTF8(true), json.Deterministic(true))
	if err != nil {
		return "", err
	}
	dec := jsontext.NewDecoder(bytes.NewReader(b))
	if dec.PeekKind() != '{' {
		return "{}", nil // 沒有提供時是 null
	}
	if _, err := dec.ReadToken(); err != nil {
		return "", err
	}
	out := []byte{'{'}
	for dec.PeekKind() != '}' {
		token, err := dec.ReadToken()
		if err != nil {
			return "", err
		}
		name := token.String() // 讀下一個值之後 token 就失效
		value, err := dec.ReadValue()
		if err != nil {
			return "", err
		}
		if !allowedMetadata[name] {
			continue
		}
		if len(out) > 1 {
			out = append(out, ',')
		}
		out = append(append(out, '"'), name...)
		out = append(append(out, '"', ':'), value...)
	}
	return string(append(out, '}')), nil
}
