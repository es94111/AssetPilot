package ledger

import (
	"net/http"
	"net/url"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/auth"
)

// dataPaths 對應 LEDGER_DATA_API_PREFIXES：這些 API 的資料屬於帳本，不屬於登入者。/api/home 與 /api/net-worth 是 Node 沒有的。
var dataPaths = []string{
	"/api/accounts", "/api/calendar", "/api/categories",
	"/api/credit-card-repayment-summaries", "/api/dashboard", "/api/home", "/api/net-worth", "/api/budgets",
	"/api/goals", "/api/repayment-plans", "/api/recurring", "/api/reports", "/api/transactions", "/api/tags", "/api/imports/progress",
	"/api/stocks", "/api/stock-transactions", "/api/stock-dividends",
	"/api/stock-recurring", "/api/stock-realized", "/api/stock-realized-pl",
	"/api/stock-performance",
	"/api/stock-settings", "/api/exchange-rates",
	"/api/reconciliation", "/api/invoices",
}

// IsDataPath 對應 isLedgerDataPath。
func (*Service) IsDataPath(path string) bool {
	for _, prefix := range dataPaths {
		if rest, ok := strings.CutPrefix(path, prefix); ok && (rest == "" || rest[0] == '/') {
			return true
		}
	}
	return false
}

// CanWrite 對應 canWriteLedger。
func CanWrite(role auth.Role) bool { return role == auth.RoleOwner || role == auth.RoleEditor }

// isRole 對應 isLedgerRole。資料庫出現不認得的角色時，一律當成不是成員。
func isRole(role auth.Role) bool { return CanWrite(role) || role == auth.RoleViewer }

func readOnlyMethod(method string) bool {
	return method == http.MethodGet || method == http.MethodHead || method == http.MethodOptions
}

// checkAccess 對應 resolveLedgerAccess。可以存取時回傳 nil。
func checkAccess(role auth.Role, method string, member bool) error {
	switch {
	case !member || !isRole(role):
		return ErrNotMember
	case !readOnlyMethod(strings.ToUpper(method)) && !CanWrite(role):
		return ErrReadOnly
	}
	return nil
}

// FileURL 對應 ledgerFileUrl：瀏覽器直接開啟的檔案連結帶不了標頭，改把帳本放在網址。
// path 是本站的路徑，不含查詢參數。
func FileURL(path, ledgerID string) string {
	if ledgerID == "" {
		return path
	}
	// URLSearchParams 不編碼 *，但會編碼 ~，和 Go 相反。
	return path + "?ledgerId=" + strings.NewReplacer("~", "%7E", "%2A", "*").Replace(url.QueryEscape(ledgerID))
}
