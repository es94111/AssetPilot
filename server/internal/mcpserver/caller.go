package mcpserver

import (
	"cmp"
	"context"
	"encoding/json/jsontext"
	"encoding/json/v2"
	"errors"
	"fmt"
	"net/http"
	"runtime/debug"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/ledger"
	"github.com/es94111/AssetPilot/server/internal/mcpauth"
	"github.com/es94111/AssetPilot/server/internal/obs"
	"github.com/es94111/AssetPilot/server/internal/rates"
	"github.com/es94111/AssetPilot/server/internal/reports"
	"github.com/es94111/AssetPilot/server/internal/store"
)

// arguments 是通過檢查的參數，沒有送的不在裡面。
type arguments map[string]any

// text 取出文字參數，沒有送時是空字串。
func (a arguments) text(name string) string { s, _ := a[name].(string); return s }

// refused 是要讓 AI 工具看到的錯誤，文字和 Node 相同。
type refused string

func (e refused) Error() string { return string(e) }

const errNotPermitted = refused("此連線沒有開啟這項權限")

// outcome 是工具執行成功的結果。
type outcome struct {
	data any
	// audit 是要寫的稽核，nil 代表不寫。憑證的欄位由 caller 填。
	audit *auditEntry
}

type auditEntry struct {
	action   string
	metadata auditMetadata
	// written 是寫入的帳本，查詢時留空。共用帳本另外留下帳本稽核。
	written ledger.Scope
}

// auditMetadata 不放金額明細與備註內容。欄位順序和 Node 相同。
type auditMetadata struct {
	Scope          string `json:"scope,omitzero"`
	CredentialID   string `json:"mcp_credential_id"`
	CredentialName string `json:"mcp_credential_name"`
	TransactionID  string `json:"transaction_id,omitzero"`
	RepaymentID    string `json:"repayment_summary_id,omitzero"`
	Summary        string `json:"transaction_summary,omitzero"`
}

// queried 是查詢工具的結果，scope 說明查了哪一類資料。
func queried(scope string, data any) outcome {
	return outcome{data, &auditEntry{action: "mcp_query", metadata: auditMetadata{Scope: scope}}}
}

// caller 以憑證的身分執行工具。
type caller struct {
	d   *core.Deps
	who *mcpauth.Credential
}

// jsNumbers 讓數字的寫法和 JSON.stringify 相同，例如 -0 寫成 0。
var jsNumbers = json.WithMarshalers(json.MarshalToFunc(func(enc *jsontext.Encoder, f float64) error {
	return enc.WriteValue(store.JSNumber(f))
}))

func encode(v any) (string, error) {
	b, err := json.Marshal(v, jsNumbers, jsontext.AllowInvalidUTF8(true))
	return string(b), err
}

// run 執行一個工具，回傳要給 AI 工具的文字。failed 代表文字是錯誤訊息。
func (c *caller) run(r *http.Request, t *tool, args arguments) (text string, failed bool) {
	var write attempt
	result, err := c.execute(context.WithValue(r.Context(), attemptKey{}, &write), t, args)
	if err == nil {
		text, err = encode(result.data)
	}
	if err != nil {
		c.auditFailure(r.Context(), t, write, err)
		return c.explain(r, t, err), true
	}
	if a := result.audit; a != nil {
		a.metadata.CredentialID, a.metadata.CredentialName = c.who.ID, c.who.Name
		entry := audit.Entry{UserID: c.who.UserID, Action: a.action, Metadata: a.metadata}
		if a.written.Shared {
			entry.LedgerID = a.written.LedgerID
		}
		c.d.Audit.WriteOperation(r.Context(), entry)
		c.d.Ledger.AuditClient(r.Context(), nil, a.written, ledger.AuditEntry{
			ActorID: c.who.UserID, Action: "MCP " + t.name, ResourceType: t.resource(),
			ResourceID: cmp.Or(a.metadata.TransactionID, a.metadata.RepaymentID), Result: "success",
		})
	}
	return text, false
}

// attempt 是這次呼叫要寫入的帳本，由 scope 填。帳本與角色以開始時為準，途中被移出或降級也照樣記下。
// readOnly 代表唯讀成員，已經拒絕。
type attempt struct {
	scope    ledger.Scope
	readOnly bool
}

type attemptKey struct{}

// refusals 讓相同的人、帳本、工具與結果每分鐘最多記一筆。一個請求可以放很多次呼叫，
// 不限制的話，唯讀成員可以用拒絕的紀錄把帳本稽核淹沒。
type refusals struct{ *httpapi.Cooldown }

func newRefusals(*core.Deps) *refusals { return &refusals{httpapi.NewCooldown(time.Minute, 10_000)} }

// auditFailure 記下失敗或被拒絕的寫入，和網頁相同，共用帳本的擁有者才看得到誰在嘗試。
func (c *caller) auditFailure(ctx context.Context, t *tool, write attempt, cause error) {
	if !write.scope.Shared || store.IsUnavailable(cause) {
		return // 查詢、個人帳本，或不是成員
	}
	result := "failed"
	if write.readOnly {
		result = "denied_read_only"
	}
	key := strings.Join([]string{c.who.UserID, write.scope.LedgerID, t.name, result}, "\x00")
	if !core.Shared(c.d, newRefusals).TryAcquire(key, c.d.Now()) {
		return
	}
	c.d.Ledger.AuditClient(ctx, nil, write.scope, ledger.AuditEntry{
		ActorID: c.who.UserID, Action: "MCP " + t.name, ResourceType: t.resource(), Result: result,
	})
}

// execute 檢查權限後執行。工具在 SDK 的 goroutine 裡執行，外層接不到 panic，要在這裡轉成錯誤，
// 否則整個伺服器會停止。
func (c *caller) execute(ctx context.Context, t *tool, args arguments) (out outcome, err error) {
	defer func() {
		if p := recover(); p != nil {
			err = fmt.Errorf("工具異常中止: %v\n%s", p, debug.Stack())
		}
	}()
	if !t.needs.allows(c.who) {
		return outcome{}, errNotPermitted
	}
	return t.run(c, ctx, args)
}

// explain 決定錯誤要怎麼告訴 AI 工具。預期內的錯誤原樣說明，其他的只寫進紀錄，
// 不透露 SQL、路徑或資料內容。Node 會把資料庫的錯誤訊息原樣送出，這裡不照做。
func (c *caller) explain(r *http.Request, t *tool, err error) string {
	var known refused
	var input rates.InputError
	switch {
	case errors.As(err, &known):
		return known.Error()
	case errors.As(err, &input):
		return input.Error()
	case errors.Is(err, reports.ErrInvalidDateRange):
		return reports.ErrInvalidDateRange.Error()
	case errors.Is(err, store.ErrLedgerGone):
		return "找不到帳本或沒有存取權"
	case r.Context().Err() != nil:
		c.d.Log.Debug("使用者已離開，MCP 工具中止", "tool", t.name)
	case store.IsUnavailable(err):
		c.d.Log.Warn("資料庫無法連線", "tool", t.name, "err", err)
		return "資料庫目前無法連線，請稍後再試"
	default:
		c.d.Log.Error("MCP 工具執行失敗", "tool", t.name, "err", err)
		obs.Capture(r, err)
	}
	return "伺服器發生錯誤，請稍後再試"
}

// scope 對應 scopeFor。每次呼叫都重新查詢成員資格，離開或被移出帳本後立刻失效。
func (c *caller) scope(ctx context.Context, args arguments, write bool) (ledger.Scope, error) {
	s, err := c.d.Ledger.ResolveScope(ctx, c.who.UserID, args.text("ledgerId"), write)
	readOnly := errors.Is(err, ledger.ErrReadOnly)
	if a, ok := ctx.Value(attemptKey{}).(*attempt); ok && write && (err == nil || readOnly) {
		*a = attempt{s, readOnly}
	}
	switch {
	case readOnly:
		return s, refused("此帳本為唯讀，你的角色為檢視者，無法新增或修改資料")
	case errors.Is(err, ledger.ErrNotMember), errors.Is(err, ledger.ErrNotFound):
		return s, refused("找不到帳本或沒有存取權")
	}
	return s, err
}

const maxPageSize = 200

// page 是分頁的位置。
type page struct {
	number float64
	size   float64
}

func (p page) limit() int64 { return int64(p.size) }
func (p page) skip() int64  { return int64((p.number - 1) * p.size) }

// paginate 對應 resolvePagination。參數檢查已經確定是正整數。
func paginate(args arguments) (page, error) {
	p := page{1, 20}
	if n, ok := args["page"].(float64); ok {
		p.number = n
	}
	if n, ok := args["pageSize"].(float64); ok {
		p.size = n
	}
	if p.size > maxPageSize {
		return p, refused(fmt.Sprintf("pageSize 不可超過 %d", maxPageSize))
	}
	return p, nil
}

// listing 是清單類工具的結果。
type listing[T any] struct {
	Items      []T     `json:"items"`
	Total      int64   `json:"total"`
	Page       float64 `json:"page"`
	PageSize   float64 `json:"pageSize"`
	TotalPages int64   `json:"totalPages"`
}

func paged[T any](p page, total int64, items []T) listing[T] {
	size := p.limit()
	return listing[T]{items, total, p.number, p.size, (total + size - 1) / size}
}

// read 用同一個時間點的資料執行查詢，總筆數和內容才會一致。
func (c *caller) read(ctx context.Context, work func(q *queries) error) error {
	return c.d.Store.ReadSnapshot(ctx, func(tx pgx.Tx) error { return work(newQueries(tx)) })
}

// orNull 把空字串變成 null，對應 value || null。
func orNull(s string) *string {
	if s == "" {
		return nil
	}
	return &s
}

// jsText 是範本字串裡的數字寫法。
func jsText(n float64) string { return jsin.Text(n) }
