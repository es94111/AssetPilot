package reconciliation

import (
	"context"
	"encoding/json/jsontext"
	"errors"
	"io"
	"math"
	"net/http"
	"strings"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/imports"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

type handlers struct{ d *core.Deps }

// Register 登記對帳匯入、欄位設定與對帳紀錄，屬於 imports 群組。
func Register(rt *httpapi.Router, d *core.Deps) {
	h := handlers{d}
	rt.API("imports", "POST /api/reconciliation/import", d.Access.LedgerWrite(h.importStatement))
	rt.API("imports", "GET /api/reconciliation/profiles", d.Access.User(h.listProfiles))
	rt.API("imports", "POST /api/reconciliation/profiles", d.Access.User(h.saveProfile))
	rt.API("imports", "DELETE /api/reconciliation/profiles", d.Access.User(h.deleteProfile))
	rt.API("imports", "GET /api/reconciliation/sessions", d.Access.User(h.listSessions))
	rt.API("imports", "GET /api/reconciliation/sessions/{sessionId}", d.Access.User(h.session))

	apitoken.BindLedger(rt, d, "GET /api/reconciliation/profiles", h.listProfiles, apitoken.ReconciliationRead)
	apitoken.BindLedger(rt, d, "POST /api/reconciliation/profiles", h.saveProfile, apitoken.ReconciliationWrite)
	apitoken.BindLedger(rt, d, "DELETE /api/reconciliation/profiles", h.deleteProfile, apitoken.ReconciliationWrite)
	apitoken.BindLedger(rt, d, "GET /api/reconciliation/sessions", h.listSessions, apitoken.ReconciliationRead)
	apitoken.BindLedger(rt, d, "GET /api/reconciliation/sessions/{sessionId}", h.session, apitoken.ReconciliationRead)
	apitoken.BindLedger(rt, d, "POST /api/reconciliation/import", h.importStatement, apitoken.ReconciliationWrite, apitoken.TransactionsRead)
}

// readBody 對應 request.json().catch(() => ({}))。內容大小已由入口限制。
func readBody(r *http.Request) (*object, error) {
	raw, err := io.ReadAll(r.Body)
	if err != nil {
		return nil, err
	}
	v, _ := parseJSON(raw)
	body, _ := v.(*object)
	return body, nil
}

func isObject(v any) bool {
	switch v.(type) {
	case *object, []any:
		return true
	}
	return false
}

// profileConfig 對應 parseProfileConfig，內容毀損時回傳 nil。
func profileConfig(raw string) *object {
	v, err := parseJSON([]byte(raw))
	if err != nil {
		return nil
	}
	config, ok := v.(*object)
	if !ok {
		return nil
	}
	columns, ok := config.values["columns"]
	if !ok || columns != nil && !isObject(columns) { // typeof null 也是 "object"
		return nil
	}
	return config
}

// csvProfile 把 JSON 的欄位設定轉成解析器的設定，對應 resolveProfile 的寬鬆轉型。
func csvProfile(v any) imports.CSVProfile {
	profile, _ := v.(*object)
	header := profile.get("hasHeader") != false
	skip := number(profile.get("skipRows"))
	if !(skip > 0) { // 包含 NaN
		skip = 0
	}
	out := imports.CSVProfile{
		HasHeader: &header, SkipRows: int(min(skip, math.MaxInt32)),
		DateFormat: textOr(profile.get("dateFormat")), AmountSign: textOr(profile.get("amountSign")),
	}
	if delimiter := profile.get("delimiter"); jsin.Truthy(delimiter) {
		var ok bool
		if out.Delimiter, ok = delimiter.(string); !ok {
			out.Delimiter = "不是文字" // Node 用 === 比對單一字元，不是文字就永遠不會分欄
		}
	}
	switch columns := profile.get("columns").(type) {
	case []any: // 陣列也是物件，只是沒有任何欄位名稱
		out.Columns = jsontext.Value("{}")
	case *object:
		names := &object{values: map[string]any{}}
		for _, field := range columns.names {
			names.set(field, textOr(columns.values[field]))
		}
		out.Columns = appendJSON(nil, names)
	}
	return out
}

// validateProfile 對應 validateProfile：用樣本試跑解析器，擋下一定無法使用的設定。
func validateProfile(v any) string {
	if !isObject(v) {
		return "缺少欄位對應設定"
	}
	profile := csvProfile(v)
	profile.SkipRows = 0 // 樣本前面沒有說明列。銀行的檔案有幾列都可以存
	_, err := imports.ParseReconciliationCSV("date,amount\n2026-01-01,1\n2026-01-02,-1", profile)
	// 樣本的欄位名稱和使用者的檔案本來就不同，只有結構錯誤才回報。
	if err == nil || strings.Contains(err.Error(), "缺少對應欄位") {
		return ""
	}
	return err.Error()
}

type profileView struct {
	ID        string         `json:"id"`
	Name      string         `json:"name"`
	CreatedAt int64          `json:"createdAt"`
	UpdatedAt int64          `json:"updatedAt"`
	Profile   jsontext.Value `json:"profile"` // 內容毀損時是 null
}

func viewProfile(row dbq.ReconciliationImportProfile) profileView {
	out := profileView{ID: row.ID, Name: row.Name, CreatedAt: row.CreatedAt, UpdatedAt: row.UpdatedAt}
	if config := profileConfig(row.Config); config != nil {
		out.Profile = appendJSON(nil, config)
	}
	return out
}

func (h handlers) listProfiles(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	rows, err := dbq.New(h.d.Store.Pool).ReconciliationProfiles(r.Context(), id.OwnerID)
	if err != nil {
		return nil, err
	}
	out := make([]profileView, len(rows))
	for i, row := range rows {
		out[i] = viewProfile(row)
	}
	return httpapi.JSON(http.StatusOK, map[string]any{"profiles": out})
}

func (h handlers) refuseDuringImport(ownerID string) error {
	if imports.StateFrom(h.d).Busy(ownerID) {
		return httpapi.Reject(http.StatusConflict, "匯入進行中，請稍候再試")
	}
	return nil
}

func lockProfiles(ctx context.Context, tx pgx.Tx, ownerID string) error {
	return store.LockOwner(ctx, tx, "reconciliation-profiles", ownerID)
}

func (h handlers) saveProfile(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	if err := h.refuseDuringImport(id.OwnerID); err != nil {
		return nil, err
	}
	body, err := readBody(r)
	if err != nil {
		return nil, err
	}
	name := textx.Trim(textOr(body.get("name")))
	if name == "" {
		return nil, httpapi.Reject(http.StatusBadRequest, "請提供欄位對應名稱")
	}
	profile := body.get("profile")
	if message := validateProfile(profile); message != "" {
		return nil, httpapi.Reject(http.StatusBadRequest, message)
	}
	saved, err := h.upsertProfile(r.Context(), id.OwnerID, textx.Slice(name, 100), string(appendJSON(nil, profile)))
	// Node 把寫入時的錯誤都回成 400，例如名稱含有資料庫不接受的字元。
	if pg, ok := errors.AsType[*pgconn.PgError](err); ok && !store.IsUnavailable(err) {
		return nil, httpapi.Reject(http.StatusBadRequest, pg.Message)
	}
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusCreated, map[string]any{"profile": viewProfile(saved)})
}

// upsertProfile 對應 upsertReconciliationProfile，同名視為更新。
// 資料表沒有唯一索引，靠鎖避免同時送出時存成好幾筆。
func (h handlers) upsertProfile(ctx context.Context, ownerID, name, config string) (saved dbq.ReconciliationImportProfile, err error) {
	now := h.d.Now().UnixMilli()
	err = h.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		if err := lockProfiles(ctx, tx, ownerID); err != nil {
			return err
		}
		q := dbq.New(tx)
		existing, err := q.ReconciliationProfileByName(ctx, dbq.ReconciliationProfileByNameParams{UserID: ownerID, Name: name})
		switch {
		case errors.Is(err, pgx.ErrNoRows):
			saved, err = q.ReconciliationInsertProfile(ctx, dbq.ReconciliationInsertProfileParams{
				ID: ids.New(), UserID: ownerID, Name: name, Config: config, NowMs: now,
			})
		case err == nil:
			saved, err = q.ReconciliationUpdateProfile(ctx, dbq.ReconciliationUpdateProfileParams{
				ID: existing, UserID: ownerID, Config: config, NowMs: now,
			})
		}
		return err
	})
	return saved, err
}

func (h handlers) deleteProfile(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	profileID := r.URL.Query().Get("id")
	if profileID == "" {
		return nil, httpapi.Reject(http.StatusBadRequest, "缺少設定 id")
	}
	if err := h.refuseDuringImport(id.OwnerID); err != nil {
		return nil, err
	}
	err := h.d.Store.InTx(r.Context(), func(tx pgx.Tx) error {
		if err := lockProfiles(r.Context(), tx, id.OwnerID); err != nil {
			return err
		}
		n, err := dbq.New(tx).ReconciliationDeleteProfile(r.Context(), dbq.ReconciliationDeleteProfileParams{ID: profileID, UserID: id.OwnerID})
		if err == nil && n == 0 {
			return httpapi.Reject(http.StatusNotFound, "找不到欄位對應設定")
		}
		return err
	})
	if err != nil {
		return nil, err
	}
	entry := h.auditEntry(r, id, "delete_reconciliation_profile")
	entry.Result, entry.Metadata = "success", map[string]string{"reconciliation_profile_id": profileID}
	h.d.Audit.WriteOperation(r.Context(), entry)
	return httpapi.JSON(http.StatusOK, map[string]bool{"ok": true})
}

func (h handlers) auditEntry(r *http.Request, id auth.Identity, action string) audit.Entry {
	entry := audit.Entry{UserID: id.ActorID, LedgerID: id.SharedLedgerID(), Role: "user", Action: action}
	if id.IsAdmin {
		entry.Role = "admin"
	}
	entry.IPAddress, entry.UserAgent = h.d.Audit.Client(r)
	return entry
}
