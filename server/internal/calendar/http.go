package calendar

import (
	"cmp"
	"net/http"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

type handlers struct{ d *core.Deps }

// Register 登記 GET /api/calendar，屬於 reports 群組。
func Register(rt *httpapi.Router, d *core.Deps) {
	rt.API("reports", "GET /api/calendar", d.Access.User(handlers{d}.show))

	apitoken.BindLedger(rt, d, "GET /api/calendar", handlers{d}.show, apitoken.ReportsRead, apitoken.PlanningRead, apitoken.TransactionsRead, apitoken.InvestmentsRead) // 有固定收支的排程
}

type apiError struct {
	Error string `json:"error"`
	Code  string `json:"code"`
	Field string `json:"field"`
}

func invalid(field, message string) error {
	return httpapi.RejectBody(http.StatusBadRequest, apiError{message, "ValidationError", field})
}

// zone 是使用者的時區，看不懂時用台北時間。
func zone(name string) string {
	if usertime.ValidZone(name) {
		return name
	}
	return usertime.Taipei
}

type page struct {
	Anchor      string                 `json:"anchor"`
	View        usertime.CalendarView  `json:"view"`
	Range       usertime.CalendarRange `json:"range"`
	Timezone    string                 `json:"timezone"`
	Today       string                 `json:"today"`
	Events      []Event                `json:"events"`
	DailyTotals map[string]DailyTotal  `json:"dailyTotals"`
}

func (h handlers) show(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	p := page{Timezone: zone(id.Timezone)}
	var err error
	if p.Today, err = usertime.Today(h.d.Now(), p.Timezone); err != nil {
		return nil, err
	}
	query := r.URL.Query()
	p.Anchor = cmp.Or(query.Get("date"), p.Today)
	p.View = usertime.CalendarView(cmp.Or(query.Get("view"), string(usertime.MonthView)))
	if !usertime.IsCalendarDate(p.Anchor) {
		return nil, invalid("date", "日期格式無效")
	}
	if p.View != usertime.MonthView && p.View != usertime.WeekView {
		return nil, invalid("view", "檢視模式無效")
	}
	first := time.Sunday
	switch query.Get("weekStart") {
	case "", "sunday":
	case "monday": // 2026-12-25 新增，Node 沒有
		first = time.Monday
	default:
		return nil, invalid("weekStart", "每週的第一天無效")
	}
	var ok bool
	if p.Range, ok = usertime.RangeFrom(p.Anchor, p.View, first); !ok {
		return nil, invalid("date", "日期範圍無效") // 超出西元 0 到 9999 年
	}
	err = h.d.Store.ReadSnapshot(r.Context(), func(tx pgx.Tx) error {
		var err error
		if p.Events, err = Events(r.Context(), tx, id.OwnerID, p.Range); err != nil {
			return err
		}
		p.DailyTotals, err = DailyTotals(r.Context(), tx, id.OwnerID, p.Range)
		return err
	})
	if err != nil {
		return nil, err
	}
	resp, err := httpapi.JSON(http.StatusOK, p)
	if err != nil {
		return nil, err
	}
	resp.Header.Set("Cache-Control", "private, no-store")
	return resp, nil
}
