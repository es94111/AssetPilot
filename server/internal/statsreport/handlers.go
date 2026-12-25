package statsreport

import (
	"cmp"
	"errors"
	"net/http"
	"strconv"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/ledger"
	"github.com/es94111/AssetPilot/server/internal/store"
)

// Register 登記排程報表的 API，屬於 admin 群組。
func Register(rt *httpapi.Router, d *core.Deps) {
	s := From(d)
	admin := func(pattern string, h func(*http.Request, auth.Identity) (*httpapi.Response, error)) {
		rt.API("admin", pattern, d.Access.Admin(h))
	}
	admin("GET /api/admin/report-schedule", s.getLegacy)
	admin("PUT /api/admin/report-schedule", s.putLegacy)
	admin("POST /api/admin/report-schedule/run-now", runLegacy)
	admin("GET /api/admin/report-schedules", s.list)
	admin("POST /api/admin/report-schedules", s.create)
	admin("PUT /api/admin/report-schedules/{id}", s.update)
	admin("DELETE /api/admin/report-schedules/{id}", s.remove)
	admin("POST /api/admin/report-schedules/{id}/run-now", s.runNow)
	rt.API("admin", "GET /api/user/report-schedules", d.Access.User(s.listOwn))
	rt.API("admin", "POST /api/user/report-schedules", d.Access.User(s.createOwn))
	rt.API("admin", "PUT /api/user/report-schedules/{id}", d.Access.User(s.updateOwn))
	rt.API("admin", "DELETE /api/user/report-schedules/{id}", d.Access.User(s.removeOwn))
}

// schedule 對應各路由的 serializeSchedule。後台的回應沒有 ledgerId，後台修改後的回應也沒有 minute。
type schedule struct {
	ID          string  `json:"id"`
	UserID      string  `json:"userId"`
	LedgerID    *string `json:"ledgerId,omitzero"`
	Freq        string  `json:"freq"`
	Hour        int64   `json:"hour"`
	Minute      *int64  `json:"minute,omitzero"`
	Weekday     int64   `json:"weekday"`
	DayOfMonth  int64   `json:"dayOfMonth"`
	Enabled     bool    `json:"enabled"`
	NotifyEmail bool    `json:"notifyEmail"`
	LastRun     int64   `json:"lastRun"`
	LastSummary string  `json:"lastSummary"`
	CreatedAt   int64   `json:"createdAt"`
	UpdatedAt   int64   `json:"updatedAt"`
	Inserted    *bool   `json:"inserted,omitzero"` // 新增時有送 clientRef 才有，false 代表這是第一次送出時存好的那一個
}

func serialize(row dbq.ReportSchedule) schedule {
	return schedule{
		ID: row.ID, UserID: row.UserID, Freq: row.Freq, Hour: row.Hour, Minute: &row.Minute, Weekday: row.Weekday, DayOfMonth: row.DayOfMonth,
		Enabled: active(row), NotifyEmail: row.NotifyEmail != 0, LastRun: row.LastRun, LastSummary: row.LastSummary,
		CreatedAt: row.CreatedAt, UpdatedAt: row.UpdatedAt,
	}
}

func serializeOwn(row dbq.ReportSchedule) schedule {
	out := serialize(row)
	ledgerID := cmp.Or(row.LedgerID, "personal:"+row.UserID)
	out.LedgerID = &ledgerID
	return out
}

func active(row dbq.ReportSchedule) bool { return row.Enabled == 1 && row.NotifyEmail != 0 }

func serializeAll(rows []dbq.ReportSchedule, one func(dbq.ReportSchedule) schedule) (*httpapi.Response, error) {
	out := make([]schedule, len(rows))
	for i, row := range rows {
		out[i] = one(row)
	}
	return httpapi.JSON(http.StatusOK, out)
}

func (s *Service) list(r *http.Request, _ auth.Identity) (*httpapi.Response, error) {
	var rows []dbq.ReportSchedule
	var err error
	if user := r.URL.Query().Get("userId"); user != "" {
		rows, err = s.queries().StatsReportSchedulesOfUser(r.Context(), user)
	} else {
		rows, err = s.queries().StatsReportSchedules(r.Context())
	}
	if err != nil {
		return nil, err
	}
	return serializeAll(rows, serialize)
}

func (s *Service) listOwn(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	rows, err := s.queries().StatsReportSchedulesOfUser(r.Context(), id.OwnerID)
	if err != nil {
		return nil, err
	}
	return serializeAll(rows, serializeOwn)
}

func (s *Service) create(r *http.Request, _ auth.Identity) (*httpapi.Response, error) {
	body := jsin.Read(r.Body, maxBody)
	if err := checkDelivery(body); err != nil {
		return nil, err
	}
	user, freq := jsin.Trim(jsin.String(body["userId"])), jsin.Trim(jsin.String(body["freq"]))
	if user == "" {
		return nil, badRequest("缺少 userId")
	}
	if !validFreq(freq) {
		return nil, badRequest("freq 須為 daily/weekly/monthly")
	}
	return s.insert(r, body, user, "", freq, serialize)
}

func (s *Service) createOwn(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body := jsin.Read(r.Body, maxBody)
	if err := checkDelivery(body); err != nil {
		return nil, err
	}
	freq := jsin.Trim(jsin.String(body["freq"]))
	if !validFreq(freq) {
		return nil, badRequest("freq 須為 daily/weekly/monthly")
	}
	ledgerID, err := s.writable(r, id, body["ledgerId"], "此帳本為唯讀，無法建立通知排程")
	if err != nil {
		return nil, err
	}
	return s.insert(r, body, id.OwnerID, ledgerID, freq, serializeOwn)
}

// writable 確認使用者可以寫入這本帳本，回傳帳本 ID。沒有指定時是個人帳本。
func (s *Service) writable(r *http.Request, id auth.Identity, value any, readOnly string) (string, error) {
	scope, err := s.d.Ledger.ResolveScope(r.Context(), id.OwnerID, jsin.String(value), true)
	switch {
	case errors.Is(err, ledger.ErrReadOnly):
		return "", httpapi.Reject(http.StatusForbidden, readOnly)
	case errors.Is(err, ledger.ErrNotMember), errors.Is(err, ledger.ErrNotFound):
		return "", httpapi.Reject(http.StatusNotFound, "找不到帳本或沒有存取權")
	}
	return scope.LedgerID, err
}

// insert 建立排程。後台建立的排程沒有 ledgerID，寄送時使用收件人的個人帳本。
//
// 同一個人用同一個 clientRef 再送一次不會多一個排程，回傳第一次存好的那一個。
func (s *Service) insert(r *http.Request, body jsin.Body, user, ledgerID, freq string, view func(dbq.ReportSchedule) schedule) (*httpapi.Response, error) {
	ref, ok := body.ClientRef()
	if !ok {
		return nil, badRequest(jsin.BadClientRef)
	}
	now := s.d.NowMS()
	id := newID(now)
	if ref != "" {
		id = ids.FromRef("report-schedule", user, ref)
	}
	var row dbq.ReportSchedule
	var inserted *bool
	err := s.d.Store.InTx(r.Context(), func(tx pgx.Tx) error {
		if ref != "" {
			if err := lockSchedule(r.Context(), tx, id); err != nil {
				return err
			}
		}
		q := dbq.New(tx)
		if _, err := q.StatsReportHoldUser(r.Context(), user); errors.Is(err, pgx.ErrNoRows) {
			return badRequest("指定的使用者不存在")
		} else if err != nil {
			return err
		}
		if body["notifyEmail"] == false {
			return badRequest("請啟用 Email 報表")
		}
		if err := store.HoldLedger(r.Context(), tx, ledgerID); err != nil {
			return err
		}
		var err error
		if ref != "" {
			row, err = q.StatsReportSchedule(r.Context(), id)
			missing := errors.Is(err, pgx.ErrNoRows)
			if inserted = new(missing); !missing {
				return err
			}
		}
		row, err = q.StatsReportInsertSchedule(r.Context(), dbq.StatsReportInsertScheduleParams{
			ID: id, UserID: user, LedgerID: ledgerID, Freq: freq,
			Hour: clampInt(body["hour"], 0, 23, 9), Minute: clampInt(body["minute"], 0, 59, 0), Weekday: clampInt(body["weekday"], 0, 6, 1),
			DayOfMonth: clampInt(body["dayOfMonth"], 0, 28, 1), Enabled: flag(body["enabled"] != false), NowMs: now,
		})
		return err
	})
	if err != nil {
		return nil, err
	}
	out := view(row)
	out.Inserted = inserted
	return httpapi.JSON(http.StatusCreated, out)
}

func newID(now int64) string { return "rs_" + strconv.FormatInt(now, 10) + "_" + ids.New()[:8] }

func (s *Service) update(r *http.Request, _ auth.Identity) (*httpapi.Response, error) {
	row, err := s.edit(r, "", "排程不存在", func(body jsin.Body, row dbq.ReportSchedule, set *dbq.StatsReportUpdateScheduleParams) {
		set.Hour = given(body, "hour", 0, 23, row.Hour)
		set.Weekday = given(body, "weekday", 0, 6, row.Weekday)
		set.DayOfMonth = given(body, "dayOfMonth", 1, 28, row.DayOfMonth)
	})
	if err != nil {
		return nil, err
	}
	out := serialize(row)
	out.Minute, out.DayOfMonth = nil, max(1, out.DayOfMonth) // 每月最後一天（0）在這個回應顯示成 1，與 Node 相同
	return httpapi.JSON(http.StatusOK, out)
}

func (s *Service) updateOwn(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body := jsin.Read(r.Body, maxBody)
	row, err := s.find(r, id.OwnerID, notMine)
	if err != nil {
		return nil, err
	}
	if err := checkDelivery(body); err != nil {
		return nil, err
	}
	var ledgerID *string
	if value, ok := body["ledgerId"]; ok { // 會用到另一條連線，所以在交易之前確認
		target, err := s.writable(r, id, value, "此帳本為唯讀，無法作為通知排程範圍")
		if err != nil {
			return nil, err
		}
		ledgerID = &target
	}
	row, err = s.save(r, body, row.ID, id.OwnerID, notMine, func(body jsin.Body, row dbq.ReportSchedule, set *dbq.StatsReportUpdateScheduleParams) {
		if freq := jsin.String(body["freq"]); validFreq(freq) {
			set.Freq = &freq
		}
		set.Hour = given(body, "hour", 0, 23, row.Hour)
		set.Minute = given(body, "minute", 0, 59, row.Minute)
		set.Weekday = given(body, "weekday", 0, 6, row.Weekday)
		set.DayOfMonth = given(body, "dayOfMonth", 0, 28, row.DayOfMonth)
		set.LedgerID = ledgerID
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, serializeOwn(row))
}

const notMine = "排程不存在或無權限"

func given(body jsin.Body, name string, low, high, current int64) *int64 {
	value, ok := body[name]
	if !ok {
		return nil
	}
	n := clampInt(value, low, high, current)
	return &n
}

// find 讀取網址指定的排程。owner 不是空字串時必須是本人的。
func (s *Service) find(r *http.Request, owner, missing string) (dbq.ReportSchedule, error) {
	return pick(r, s.queries(), r.PathValue("id"), owner, missing)
}

func pick(r *http.Request, q *dbq.Queries, id, owner, missing string) (dbq.ReportSchedule, error) {
	row, err := q.StatsReportSchedule(r.Context(), id)
	if errors.Is(err, pgx.ErrNoRows) || (err == nil && owner != "" && row.UserID != owner) {
		return row, httpapi.Reject(http.StatusNotFound, missing)
	}
	return row, err
}

type changer func(body jsin.Body, row dbq.ReportSchedule, set *dbq.StatsReportUpdateScheduleParams)

func (s *Service) edit(r *http.Request, owner, missing string, change changer) (dbq.ReportSchedule, error) {
	body := jsin.Read(r.Body, maxBody)
	row, err := s.find(r, owner, missing)
	if err != nil {
		return row, err
	}
	if err := checkDelivery(body); err != nil {
		return row, err
	}
	return s.save(r, body, row.ID, owner, missing, change)
}

// save 上鎖後重新讀取排程，再檢查啟用狀態並寫入有提供的欄位。
func (s *Service) save(r *http.Request, body jsin.Body, id, owner, missing string, change changer) (row dbq.ReportSchedule, err error) {
	err = s.d.Store.InTx(r.Context(), func(tx pgx.Tx) error {
		if err := lockSchedule(r.Context(), tx, id); err != nil {
			return err
		}
		q := dbq.New(tx)
		if row, err = pick(r, q, id, owner, missing); err != nil {
			return err
		}
		set := dbq.StatsReportUpdateScheduleParams{ID: id}
		change(body, row, &set)
		nextEnabled, nextEmail := active(row), row.NotifyEmail != 0
		if v, ok := body["enabled"].(bool); ok {
			n := flag(v)
			set.Enabled, nextEnabled = &n, v
		}
		if v, ok := body["notifyEmail"].(bool); ok {
			n := flag(v)
			set.NotifyEmail, nextEmail = &n, v
		}
		if nextEnabled && !nextEmail {
			return badRequest("請先啟用 Email 報表")
		}
		if set == (dbq.StatsReportUpdateScheduleParams{ID: id}) {
			return badRequest("請至少更新一個欄位")
		}
		if set.Enabled == nil && row.Enabled == 1 && !active(row) {
			off := int64(0) // 舊的 LINE 排程補開 Email 時先維持停用，等使用者自己啟用
			set.Enabled = &off
		}
		if set.LedgerID != nil {
			if err := store.HoldLedger(r.Context(), tx, *set.LedgerID); err != nil {
				return err
			}
		}
		set.NowMs = s.d.NowMS()
		row, err = q.StatsReportUpdateSchedule(r.Context(), set)
		return err
	})
	return row, err
}

func (s *Service) remove(r *http.Request, _ auth.Identity) (*httpapi.Response, error) {
	return s.delete(r, "", "排程不存在")
}

func (s *Service) removeOwn(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	return s.delete(r, id.OwnerID, notMine)
}

func (s *Service) delete(r *http.Request, owner, missing string) (*httpapi.Response, error) {
	row, err := s.find(r, owner, missing)
	if err != nil {
		return nil, err
	}
	n, err := s.queries().StatsReportDeleteSchedule(r.Context(), row.ID)
	if err != nil {
		return nil, err
	}
	if n == 0 { // 另一個請求剛刪除
		return nil, httpapi.Reject(http.StatusNotFound, missing)
	}
	return httpapi.Empty(http.StatusNoContent), nil
}

func (s *Service) runNow(r *http.Request, _ auth.Identity) (*httpapi.Response, error) {
	row, err := s.find(r, "", "排程不存在")
	if err != nil {
		return nil, err
	}
	result, err := s.RunNow(r.Context(), row.ID, "管理員手動")
	if err != nil {
		return nil, err
	}
	if result.Status == "no_email_service" {
		return httpapi.JSON(http.StatusServiceUnavailable, struct {
			Result `json:",inline"`
			Error  string `json:"error"`
		}{result, "寄信服務未設定（請設定 EMAIL_PROVIDER_PRIMARY 環境變數）"})
	}
	if result.Channels == nil {
		return httpapi.JSON(http.StatusOK, result)
	}
	return httpapi.JSON(http.StatusOK, struct { // 嘗試寄信後一定有 provider，沒寄成功時是 null
		Result   `json:",inline"`
		Provider *string `json:"provider"`
	}{result, result.Provider})
}

func runLegacy(*http.Request, auth.Identity) (*httpapi.Response, error) {
	return nil, httpapi.Reject(http.StatusNotImplemented, "手動執行報表排程需要伺服器程序支援，請使用 node server.js 模式")
}
