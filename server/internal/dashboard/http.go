package dashboard

import (
	"net/http"
	"regexp"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/usersettings"
)

type handlers struct{ d *core.Deps }

// Register 登記儀表板、新首頁與總資產走勢，屬於 reports 群組。
func Register(rt *httpapi.Router, d *core.Deps) {
	rt.API("reports", "GET /api/home", d.Access.User(handlers{d}.home))
	rt.API("reports", "GET /api/net-worth", d.Access.User(handlers{d}.netWorth))
	rt.API("reports", "GET /api/dashboard", d.Access.User(handlers{d}.show))

	// 首頁有預算和即將入帳的固定收支，儀表板有儲蓄目標。
	apitoken.BindLedger(rt, d, "GET /api/home", handlers{d}.home, apitoken.ReportsRead, apitoken.PlanningRead, apitoken.TransactionsRead, apitoken.AccountsRead, apitoken.InvestmentsRead, apitoken.InvoicesRead)
	apitoken.BindLedger(rt, d, "GET /api/net-worth", handlers{d}.netWorth, apitoken.ReportsRead, apitoken.AccountsRead, apitoken.InvestmentsRead)
	apitoken.BindLedger(rt, d, "GET /api/dashboard", handlers{d}.show, apitoken.ReportsRead, apitoken.PlanningRead, apitoken.AccountsRead, apitoken.TransactionsRead, apitoken.InvestmentsRead, apitoken.InvoicesRead)
}

var yearMonth = regexp.MustCompile(`^\d{4}-(0[1-9]|1[0-2])$`)

func (h handlers) show(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	month := r.URL.Query().Get("yearMonth")
	if !yearMonth.MatchString(month) { // 看不懂的月份當成沒有指定
		month = ""
	}
	now := h.d.Now()
	var out payload
	err := h.d.Store.ReadSnapshot(r.Context(), func(tx pgx.Tx) error {
		var err error
		if out, err = load(r.Context(), tx, now, id, month); err != nil {
			return err
		}
		out.Preferences, err = usersettings.LoadDashboard(r, tx, id.ActorID)
		return err
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, out)
}
