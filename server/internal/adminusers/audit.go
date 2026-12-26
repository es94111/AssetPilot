package adminusers

import (
	"encoding/json"
	"encoding/json/jsontext"
	"errors"
	"fmt"
	"math"
	"net/http"
	"strconv"
	"strings"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
)

const purgeConfirm = "PURGE_EXPIRED_AUDIT_LOGS"

type auditRow struct {
	ID               string `json:"id"`
	UserID           string `json:"user_id"`
	Role             string `json:"role"`
	Action           string `json:"action"`
	IPAddress        string `json:"ip_address"`
	UserAgent        string `json:"user_agent"`
	Timestamp        string `json:"timestamp"`
	Result           string `json:"result"`
	IsAdminOperation int64  `json:"is_admin_operation"`
	Metadata         any    `json:"metadata"`
}

type auditPage struct {
	Data       []auditRow `json:"data"`
	Total      int64      `json:"total"`
	Page       float64    `json:"page"`
	TotalPages float64    `json:"totalPages"`
}

func serializeAudit(r dbq.DataOperationAuditLog) auditRow {
	out := auditRow{
		ID: r.ID, UserID: r.UserID, Role: r.Role, Action: r.Action, IPAddress: text(r.IpAddress), UserAgent: text(r.UserAgent),
		Timestamp: r.Timestamp, Result: r.Result, Metadata: parseMetadata(text(r.Metadata)),
	}
	if r.IsAdminOperation != nil {
		out.IsAdminOperation = *r.IsAdminOperation
	}
	return out
}

// parseMetadata 對應 serializeAuditRow 裡的 JSON.parse。不是 JSON 的舊資料放在 raw 欄位。
func parseMetadata(raw string) any {
	if raw == "" {
		return struct{}{}
	}
	// 原樣送出可以保留欄位順序。重複欄位之類 JavaScript 接受、但不能原樣輸出的內容，再解開重組。
	if v := jsontext.Value(raw); v.IsValid() {
		return v
	}
	var v any
	if json.Unmarshal([]byte(raw), &v) == nil {
		return v
	}
	return map[string]string{"raw": raw}
}

// auditFilter 對應 parseAuditQuery，回傳 WHERE 條件與參數。ownerID 不是空字串時只看這個人的紀錄。
//
// 只組出有用到的條件，資料庫才能依條件選擇索引。
func auditFilter(r *http.Request, ownerID string) (where string, args []any) {
	var conditions []string
	add := func(condition string, value any) {
		args = append(args, value)
		conditions = append(conditions, fmt.Sprintf(condition, len(args)))
	}
	if ownerID == "" {
		ownerID = query(r, "user_id")
	}
	if ownerID != "" {
		add("user_id = $%d", ownerID)
	}
	var actions []string
	for action := range strings.SplitSeq(query(r, "action"), ",") {
		if action = jsin.Trim(action); action != "" {
			actions = append(actions, action)
		}
	}
	if len(actions) > 0 {
		add("action = ANY($%d::text[])", actions)
	}
	switch result := query(r, "result"); result {
	case "failed": // 有兩種寫法，見各處的 Result
		add("result = ANY($%d::text[])", []string{"failed", "failure"})
	case "success", "rolled_back":
		add("result = $%d", result)
	}
	if start := query(r, "start"); start != "" {
		add(`"timestamp" >= $%d`, start)
	}
	if end := query(r, "end"); end != "" {
		add(`"timestamp" <= $%d`, end)
	}
	if len(conditions) > 0 {
		where = " WHERE " + strings.Join(conditions, " AND ")
	}
	return where, args
}

// auditRows 讀取符合條件的紀錄，limit 是空字串時不限筆數。條件的內容一律用參數傳入。
func (h handlers) auditRows(r *http.Request, where string, args []any, limit string) ([]dbq.DataOperationAuditLog, error) {
	rows, err := h.d.Store.Pool.Query(r.Context(), `SELECT id, user_id, role, action, ip_address, user_agent, "timestamp", result, is_admin_operation, metadata
		FROM data_operation_audit_log`+where+` ORDER BY "timestamp" DESC`+limit, args...)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, pgx.RowToStructByPos[dbq.DataOperationAuditLog])
}

func (h handlers) auditPage(r *http.Request, ownerID string) (*httpapi.Response, error) {
	page := max(1, orElse(queryInt(r, "page", 1), 1))
	pageSize := max(1, min(200, orElse(queryInt(r, "pageSize", 50), 50)))
	where, args := auditFilter(r, ownerID)
	var total int64
	if err := h.d.Store.Pool.QueryRow(r.Context(), "SELECT count(*) FROM data_operation_audit_log"+where, args...).Scan(&total); err != nil {
		return nil, err
	}
	offset := (page - 1) * pageSize
	if offset >= 1<<63 { // 資料庫不接受，Node 也是 500
		return nil, errors.New("稽核紀錄的頁碼超出範圍")
	}
	limit := fmt.Sprintf(" LIMIT $%d OFFSET $%d", len(args)+1, len(args)+2)
	rows, err := h.auditRows(r, where, append(args, int64(pageSize), int64(offset)), limit)
	if err != nil {
		return nil, err
	}
	out := auditPage{Data: make([]auditRow, len(rows)), Total: total, Page: page, TotalPages: max(1, math.Ceil(float64(total)/pageSize))}
	for i, row := range rows {
		out.Data[i] = serializeAudit(row)
	}
	return httpapi.JSON(http.StatusOK, out)
}

func (h handlers) listAudit(r *http.Request, _ auth.Identity) (*httpapi.Response, error) {
	return h.auditPage(r, "")
}

// ownAudit 對應 GET /api/user/data-audit。
func (h handlers) ownAudit(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	return h.auditPage(r, id.OwnerID)
}

func (h handlers) exportAudit(r *http.Request, _ auth.Identity) (*httpapi.Response, error) {
	where, args := auditFilter(r, "")
	rows, err := h.auditRows(r, where, args, "")
	if err != nil {
		return nil, err
	}
	headers := []string{"id", "user_id", "role", "action", "ip_address", "user_agent", "timestamp", "result", "is_admin_operation", "metadata"}
	cells := make([][]any, len(rows))
	for i, v := range rows {
		cells[i] = []any{v.ID, v.UserID, v.Role, v.Action, v.IpAddress, v.UserAgent, v.Timestamp, v.Result, v.IsAdminOperation, textOr(text(v.Metadata), "{}")}
	}
	resp := httpapi.Bytes(http.StatusOK, "text/csv; charset=utf-8", []byte(audit.BuildCSV(headers, cells)))
	// 檔名用伺服器所在時區的時間，對應 makeBackupTimestamp。
	resp.Header.Set("Content-Disposition", `attachment; filename="audit-log-`+h.d.Now().Format("20060102150405")+`.csv"`)
	return resp, nil
}

func (h handlers) purgeAudit(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	if jsin.Read(r.Body, maxBody)["confirm"] != purgeConfirm {
		return nil, httpapi.Reject(http.StatusBadRequest, "清除逾期稽核紀錄需帶 confirm="+purgeConfirm+" 確認參數")
	}
	var out Purged
	err := h.d.Store.InTx(r.Context(), func(tx pgx.Tx) (err error) {
		out, err = PurgeExpiredAudit(r.Context(), tx, h.d.Now())
		return err
	})
	if errors.Is(err, ErrInvalidRetention) {
		return nil, httpapi.Reject(http.StatusBadRequest, "稽核保留天數設定值無效，未刪除任何紀錄，請先修正保留設定")
	}
	if err != nil {
		return nil, err
	}
	// 刪除之後才寫入，這一筆在保留期內，會留下誰在什麼時候清除。
	h.d.Audit.SensitiveAction(r, id, "admin.audit.purge", "success", struct {
		Deleted int64   `json:"deleted_count"`
		Days    string  `json:"retention_days"`
		Cutoff  *string `json:"cutoff"`
	}{out.Deleted, out.Retention.Value, out.Retention.Cutoff})
	return httpapi.JSON(http.StatusOK, struct {
		OK      bool    `json:"ok"`
		Deleted int64   `json:"deleted"`
		Days    string  `json:"retention_days"`
		Cutoff  *string `json:"cutoff"`
	}{true, out.Deleted, out.Retention.Value, out.Retention.Cutoff})
}

func (h handlers) retention(r *http.Request, _ auth.Identity) (*httpapi.Response, error) {
	days, err := dbq.New(h.d.Store.Pool).AdminAuditRetention(r.Context())
	if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, map[string]string{"retention_days": textOr(text(days), defaultRetention)})
}

func (h handlers) setRetention(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	days := jsin.String(jsin.Read(r.Body, maxBody)["retention_days"])
	if _, ok := retentionDays[days]; !ok && days != forever {
		return nil, httpapi.Reject(http.StatusBadRequest, "retention_days 必須為 30 / 90 / 180 / 365 / forever 之一")
	}
	err := dbq.New(h.d.Store.Pool).AdminSetAuditRetention(r.Context(), dbq.AdminSetAuditRetentionParams{Days: days, Now: h.d.NowMS(), UpdatedBy: id.OwnerID})
	if err != nil {
		return nil, err
	}
	// 縮短保留天數會讓較舊的紀錄被清除，所以要留下是誰改的。
	h.d.Audit.SensitiveAction(r, id, "admin.audit.retention_update", "success", struct {
		Days string `json:"retention_days"`
	}{days})
	return httpapi.JSON(http.StatusOK, struct {
		OK   bool   `json:"ok"`
		Days string `json:"retention_days"`
	}{true, days})
}

// query 對應 searchParams.get(name) || ""。
func query(r *http.Request, name string) string {
	if values := apitoken.QueryValues(r, name); len(values) > 0 {
		return values[0]
	}
	return ""
}

// queryInt 對應 parseInt(searchParams.get(name) || fallback, 10)，開頭不是數字時是 NaN。
func queryInt(r *http.Request, name string, fallback float64) float64 {
	s := query(r, name)
	if s == "" {
		return fallback
	}
	s = strings.TrimLeftFunc(s, jsin.IsSpace)
	end := 0
	if s != "" && (s[0] == '+' || s[0] == '-') {
		end = 1
	}
	digits := end
	for end < len(s) && s[end] >= '0' && s[end] <= '9' {
		end++
	}
	if end == digits {
		return math.NaN()
	}
	f, _ := strconv.ParseFloat(s[:end], 64)
	return f
}

// orElse 對應 value || fallback。
func orElse(v, fallback float64) float64 {
	if v == 0 || math.IsNaN(v) {
		return fallback
	}
	return v
}
