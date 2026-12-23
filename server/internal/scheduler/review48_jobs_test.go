package scheduler_test

import (
	"testing"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/scheduler"
)

// 48 號審查：請求已經由 Go 處理，工作卻沒有列進 ASSETPILOT_GO_JOBS。
//
// 這 6 項工作靠「已登入的請求」觸發。Node 收不到請求就不會做，Go 則以為 Node 會做，結果兩邊都不做，
// 啟動時也沒有任何警告。設定的兩個變數必須一起改，少改一個就會漏掉固定收支、定期定額與報表。
func TestReview48NobodyRunsRequestJobs(t *testing.T) {
	a, rec := traced(t, "") // GO_ROUTES 是 all
	a.Token("u1")
	rec.take()
	scheduler.New(a.Deps, scheduler.Options{}).RunOnce(t.Context())
	if w := a.Do("u1", "GET", "/api/accounts", nil); w.Code != 200 { // 由 Go 回應，沒有轉給 Node
		t.Fatal(w.Code, w.Body)
	}
	a.Deps.Tasks.Wait()
	seen := rec.take()
	for _, job := range []string{
		config.JobRecurring, config.JobStockRecurring, config.JobStockPrice, config.JobWebhook, config.JobAuditPrune, config.JobReports,
	} {
		if seen[signature[job]] == 0 {
			t.Errorf("%s 兩邊都沒有做", job)
		}
	}
}
