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
