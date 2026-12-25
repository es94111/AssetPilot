package export

import (
	"cmp"
	"errors"
	"net/http"
	"slices"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/reports"
)

// RegisterReports 登記報表匯出。
func RegisterReports(rt *httpapi.Router, d *core.Deps) {
	rt.API("reports", "GET /api/reports/export", d.Access.User(handlers{d}.reports))

	apitoken.BindLedger(rt, d, "GET /api/reports/export", handlers{d}.reports, apitoken.ExportRead, apitoken.TransactionsRead, apitoken.ReportsRead)
}

// currencyError 和 GET /api/reports 不同，代碼無效時沒有 baseCurrency。
type currencyError struct {
	Error        string `json:"error"`
	Code         string `json:"code"`
	BaseCurrency string `json:"baseCurrency,omitzero"`
}

type reportFilter struct {
	Type         string `json:"type"`
	BaseCurrency string `json:"baseCurrency"`
	RateSource   string `json:"rateSource"`
}

type reportMetadata struct {
	Rows     int          `json:"rows"`
	ByteSize int          `json:"byteSize"`
	DateFrom string       `json:"dateFrom"`
	DateTo   string       `json:"dateTo"`
	Filename string       `json:"filename"`
	Scope    string       `json:"scope"`
	Filter   reportFilter `json:"filterParams"`
}

const twd = "TWD"

// reports 對應 app/api/reports/export，匯出一段期間各分類的合計。只有 CSV，稽核也和其他匯出不同，所以不用 Respond。
func (h handlers) reports(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	get := func(name string) string {
		if v := apitoken.QueryValues(r, name); len(v) > 0 {
			return v[0]
		}
		return ""
	}
	o := reports.SummaryOptions{Type: "expense"}
	if get("type") == "income" {
		o.Type = "income"
	}
	if from := get("from"); audit.IsValidISO8601Date(from) { // 格式不對的日期直接忽略
		o.From = from
	}
	if to := get("to"); audit.IsValidISO8601Date(to) {
		o.To = to
	}
	base, ok := reports.ResolveBaseCurrency(get("baseCurrency"))
	if !ok {
		return nil, httpapi.RejectBody(http.StatusBadRequest, currencyError{Error: "不是有效的 ISO 4217 幣別代碼", Code: "InvalidCurrency"})
	}

	var s reports.Summary
	var rate *reports.CurrencyContext
	err := h.d.Store.ReadSnapshot(r.Context(), func(tx pgx.Tx) error {
		var err error
		if s, err = reports.LoadSummary(r.Context(), tx, h.d.Now(), id.OwnerID, o, id.Timezone); err != nil || base == twd {
			return err
		}
		rate, err = reports.LoadCurrencyContext(r.Context(), h.d, tx, id.OwnerID, base)
		return err
	})
	switch {
	case errors.Is(err, reports.ErrInvalidDateRange):
		return nil, httpapi.Reject(http.StatusBadRequest, err.Error())
	case err != nil:
		return nil, err
	case rate == nil && base != twd:
		return nil, httpapi.RejectBody(http.StatusBadRequest, currencyError{"無法取得 " + base + " 匯率，請先於匯率設定新增", "RateUnavailable", base})
	}
	source, fetchedAt := "TWD（既有基準）", "無須換算"
	if rate != nil {
		if s, err = reports.ConvertSummary(s, rate.Rate.RateToBase, base); err != nil {
			return nil, err
		}
		source, fetchedAt = reports.RateSourceLabel(rate.Rate.Source), cmp.Or(text(rate.Rate.FetchedAt), "未提供")
	}

	rows := reportRows(s, typeNames[o.Type], base, source, fetchedAt)
	body := []byte(audit.BuildCSV([]string{"期間起始", "期間結束", "類型", "上層分類", "分類", "金額", "幣別", "匯率來源", "匯率時間"}, rows))
	name := "reports-" + h.d.Now().UTC().Format("20060102") + ".csv"
	meta := reportMetadata{len(rows), len(body), s.PeriodStart, s.PeriodEnd, name, "personal", reportFilter{o.Type, base, source}}
	if id.Ledger != nil && id.Ledger.Shared {
		meta.Scope = "shared_ledger"
	}
	// 和其他匯出不同，這裡記的是登入的人，不是帳本的資料擁有者。
	e := audit.Entry{UserID: id.ActorID, LedgerID: id.SharedLedgerID(), Role: "user", Action: "export_reports", Metadata: meta}
	if id.IsAdmin {
		e.Role = "admin"
	}
	e.IPAddress, e.UserAgent = h.d.Audit.Client(r)
	h.d.Audit.WriteOperation(r.Context(), e)
	return &httpapi.Response{Status: http.StatusOK, Body: body, Header: http.Header{
		"Content-Type": {"text/csv; charset=utf-8"}, "Content-Disposition": {`attachment; filename="` + name + `"`},
	}}, nil
}

// reportRows 依金額由大到小列出有金額的分類，最後一列是合計。金額相同時維持報表原本的順序。
func reportRows(s reports.Summary, kind, base, source, fetchedAt string) [][]any {
	nodes := slices.DeleteFunc(slices.Clone(s.CategoryBreakdown), func(n reports.CategoryNode) bool { return !(n.Total > 0) })
	slices.SortStableFunc(nodes, func(a, b reports.CategoryNode) int { return cmp.Compare(b.Total, a.Total) })
	line := func(parent, name string, total float64) []any {
		return []any{s.PeriodStart, s.PeriodEnd, kind, parent, name, total, base, source, fetchedAt}
	}
	rows := make([][]any, 0, len(nodes)+1)
	for _, n := range nodes {
		rows = append(rows, line(n.ParentName, n.Name, n.Total))
	}
	return append(rows, line("", "合計", s.Total))
}
