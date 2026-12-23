package config

import (
	"slices"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/textx"
)

// 可以交給 Go 的自動工作，名稱與 lib/goJobs.ts 相同。
const (
	JobRecurring      = "recurring"
	JobInvoiceMatch   = "invoice-match"
	JobStockRecurring = "stock-recurring"
	JobStockPrice     = "stock-price"
	JobWebhook        = "webhook"
	JobPush           = "push"
	JobAuditPrune     = "audit-prune"
	JobReports        = "reports"
	JobRestic         = "restic"
	JobKeyring        = "keyring"
)

// Jobs 回傳全部可交接的工作名稱。
func Jobs() []string {
	return []string{
		JobRecurring, JobInvoiceMatch, JobStockRecurring, JobStockPrice, JobWebhook,
		JobPush, JobAuditPrune, JobReports, JobRestic, JobKeyring,
	}
}

// requestJobs 由已登入的請求觸發，收到請求的那一邊才有機會執行。其餘的工作有自己的計時器。
var requestJobs = []string{JobRecurring, JobStockRecurring, JobStockPrice, JobWebhook, JobAuditPrune, JobReports}

// Unattended 回傳兩邊都不會執行的工作：請求全部由其中一邊處理，工作卻交給另一邊。
func Unattended(env Env) []string {
	routes := strings.FieldsFunc(env.Get("GO_ROUTES"), func(r rune) bool { return r == ',' || r == ' ' })
	return slices.DeleteFunc(slices.Clone(requestJobs), func(job string) bool {
		if GoRuns(env, job) {
			return len(routes) > 0
		}
		return !slices.Contains(routes, "all")
	})
}

// GoRuns 判斷這項自動工作是否由 Go 執行，結果與 Node 的 nodeRunsJob 相反。
// 只看 ASSETPILOT_GO_JOBS 明確列出的名稱，區分大小寫，其餘都由 Node 執行。
func GoRuns(env Env, job string) bool {
	if !slices.Contains(Jobs(), job) {
		return false
	}
	for name := range strings.SplitSeq(env.Get("ASSETPILOT_GO_JOBS"), ",") {
		if textx.Trim(name) == job {
			return true
		}
	}
	return false
}
