package userdata

import (
	"context"
	"errors"
	"net/http"
	"strconv"

	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ledger"
	"github.com/es94111/AssetPilot/server/internal/store"
)

const (
	bundleFormat  = "assetpilot-user-bundle"
	bundleVersion = 1
)

// bundleTable 是資料包裡的一張表，keys 是判斷重複用的主鍵。
type bundleTable struct {
	name string
	keys []string
}

// dataTables 對應 DATA_TABLES，順序也是寫入的順序：被參照的表在前面。
var dataTables = []bundleTable{
	{"categories", []string{"id"}},
	{"deleted_defaults", []string{"user_id", "default_key"}},
	{"accounts", []string{"id"}},
	{"transactions", []string{"id"}},
	{invoicesTable, []string{"id"}},
	{invoiceItemsTable, []string{"id"}},
	{tagsTable, []string{"id"}},
	{tagLinksTable, []string{"transaction_id", "tag_id"}},
	{"credit_card_repayment_summaries", []string{"id"}},
	{"exchange_rates", []string{"user_id", "currency"}},
	{"exchange_rate_settings", []string{"user_id"}},
	{"budgets", []string{"id"}},
	{"recurring", []string{"id"}},
	{"stocks", []string{"id"}},
	{"stock_transactions", []string{"id"}},
	{"stock_dividends", []string{"id"}},
	{"stock_recurring", []string{"id"}},
	{"stock_settings", []string{"user_id"}},
	{"user_settings", []string{"user_id"}},
}

// legacyTables 對應 LEGACY_DATA_TABLES。只有從舊版升級上來的資料庫才可能有這兩張表。
var legacyTables = []bundleTable{
	{"invoice_carriers", []string{"id"}},
	{"invoice_imports", []string{"id"}},
}

// 需要特別處理的表。
const (
	invoicesTable     = "expense_invoices"
	invoiceItemsTable = "expense_invoice_items"
	tagsTable         = "transaction_tags"
	tagLinksTable     = "transaction_tag_links"
	attachmentsTable  = "transaction_attachments"
)

// bundleError 對應 BundleError，文字可以直接給使用者看。
type bundleError string

func (e bundleError) Error() string { return string(e) }

// bundleScope 找出要備份或還原的帳本。共用帳本只有擁有者可以使用。
func bundleScope(ctx context.Context, d *core.Deps, id auth.Identity, ledgerID string) (ledger.Scope, error) {
	scope, err := d.Ledger.ResolveBundle(ctx, id.OwnerID, ledgerID)
	switch {
	case errors.Is(err, ledger.ErrNotOwner):
		return scope, bundleError("只有共享帳本的擁有者可以備份或還原此帳本")
	case errors.Is(err, ledger.ErrNotMember), errors.Is(err, ledger.ErrNotFound), errors.Is(err, ledger.ErrReadOnly):
		return scope, bundleError("找不到帳本或沒有存取權")
	}
	return scope, err
}

// jsText 對應 String(value)，只處理 JSON 會出現的型別。null 是空字串，對應 value ?? ""。
func jsText(v any) string {
	switch x := v.(type) {
	case nil:
		return ""
	case string:
		return x
	case bool:
		return strconv.FormatBool(x)
	case float64:
		return string(store.JSNumber(x))
	}
	return "[object Object]"
}

// writeAudit 寫入資料包的稽核。裝置存原文，不像其他敏感操作會附上裝置識別碼。
func (h handlers) writeAudit(r *http.Request, id auth.Identity, action, result string, metadata any) {
	role := "user"
	if id.IsAdmin {
		role = "admin"
	}
	ip, _ := h.d.Audit.Client(r)
	h.d.Audit.WriteOperation(r.Context(), audit.Entry{
		UserID: id.ActorID, LedgerID: id.SharedLedgerID(), Role: role, Action: action, IPAddress: ip, UserAgent: httpapi.Header(r.Header, "User-Agent"),
		Result: result, Metadata: metadata,
	})
}
