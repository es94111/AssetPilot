package adminusers

import (
	"context"
	"net/http"
	"slices"
	"strconv"
	"strings"
	"sync"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/userdata"
)

const (
	batchDeleteConfirm = "DELETE_LOGIN_AUDIT_LOGS"
	batchDeleteMax     = 500
)

type ownLogin struct {
	LoginAt      int64  `json:"loginAt"`
	IPAddress    string `json:"ipAddress"`
	Country      string `json:"country"`
	LoginMethod  string `json:"loginMethod"`
	Device       string `json:"device"`
	DeviceID     string `json:"deviceId"`
	IsAdminLogin bool   `json:"isAdminLogin"`
}

// ownLogins 對應 GET /api/user/login-audit。
func (h handlers) ownLogins(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	rows, err := dbq.New(h.d.Store.Pool).AdminUserLogins(r.Context(), id.OwnerID)
	if err != nil {
		return nil, err
	}
	logs := make([]ownLogin, len(rows))
	for i, l := range rows {
		logs[i] = ownLogin{
			LoginAt: l.LoginAt, IPAddress: textOr(l.IpAddress, "unknown"), Country: textOr(text(l.Country), "-"),
			LoginMethod: textOr(text(l.LoginMethod), "password"), Device: auth.DescribeDevice(text(l.UserAgent)),
			DeviceID: text(l.DeviceID), IsAdminLogin: truthy(l.IsAdminLogin),
		}
	}
	return httpapi.JSON(http.StatusOK, map[string]any{"logs": logs})
}

type adminLogin struct {
	ID          string `json:"id"`
	LoginAt     int64  `json:"loginAt"`
	IPAddress   string `json:"ipAddress"`
	Country     string `json:"country"`
	LoginMethod string `json:"loginMethod"`
	Device      string `json:"device"`
	UserAgent   string `json:"userAgent"`
}

type loginAttempt struct {
	adminLogin
	UserID        *string `json:"userId"`
	Email         string  `json:"email"`
	DisplayName   string  `json:"displayName"`
	IsAdminLogin  bool    `json:"isAdminLogin"`
	IsSuccess     bool    `json:"isSuccess"`
	FailureReason string  `json:"failureReason"`
}

type loginList[T any] struct {
	Scope string `json:"scope"`
	Logs  []T    `json:"logs"`
}

func newAdminLogin(id string, at int64, ip string, country, method, ua *string) adminLogin {
	return adminLogin{
		ID: textOr(id, "ts:"+strconv.FormatInt(at, 10)), LoginAt: at, IPAddress: textOr(ip, "unknown"),
		Country: textOr(text(country), "-"), LoginMethod: textOr(text(method), "password"),
		Device: auth.DescribeDevice(text(ua)), UserAgent: text(ua),
	}
}

// listLogins 對應 GET /api/admin/login-audit。scope 是 admin-self 時只看自己的管理員登入。
func (h handlers) listLogins(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	q := dbq.New(h.d.Store.Pool)
	if scope := strings.ToLower(userdata.ParseQuery(r.URL.RawQuery)["scope"]); scope == "admin-self" || scope == "admin_self" {
		rows, err := q.AdminOwnLogins(r.Context(), id.OwnerID)
		if err != nil {
			return nil, err
		}
		fill := make([]missingCountry, len(rows))
		for i := range rows {
			fill[i] = missingCountry{rows[i].ID, rows[i].IpAddress, &rows[i].Country}
		}
		h.fillCountries(r.Context(), fill, func(ctx context.Context, id string, country *string) error {
			return q.AuthSetLoginAuditCountry(ctx, dbq.AuthSetLoginAuditCountryParams{Country: country, ID: id})
		})
		logs := make([]adminLogin, len(rows))
		for i, l := range rows {
			logs[i] = newAdminLogin(l.ID, l.LoginAt, l.IpAddress, l.Country, l.LoginMethod, l.UserAgent)
		}
		return httpapi.JSON(http.StatusOK, loginList[adminLogin]{"admin-self", logs})
	}

	rows, err := q.AdminLoginAttempts(r.Context())
	if err != nil {
		return nil, err
	}
	fill := make([]missingCountry, len(rows))
	for i := range rows {
		fill[i] = missingCountry{rows[i].ID, rows[i].IpAddress, &rows[i].Country}
	}
	h.fillCountries(r.Context(), fill, func(ctx context.Context, id string, country *string) error {
		return q.AuthSetLoginAttemptCountry(ctx, dbq.AuthSetLoginAttemptCountryParams{Country: country, ID: id})
	})
	logs := make([]loginAttempt, len(rows))
	for i, l := range rows {
		logs[i] = loginAttempt{
			adminLogin: newAdminLogin(l.ID, l.LoginAt, l.IpAddress, l.Country, l.LoginMethod, l.UserAgent),
			UserID:     l.UserID, Email: l.Email, DisplayName: text(l.DisplayName),
			IsAdminLogin: truthy(l.IsAdminLogin), IsSuccess: truthy(l.IsSuccess), FailureReason: text(l.FailureReason),
		}
	}
	return httpapi.JSON(http.StatusOK, loginList[loginAttempt]{"all", logs})
}

// missingCountry 是一列登入紀錄，country 指向要補上的欄位。
type missingCountry struct {
	id, ip  string
	country **string
}

// fillCountries 對應 enrichAndPersistCountry：補上還沒有國家的紀錄並存起來。
//
// 每個 IP 只查一次，全部同時查，所以最多等一次查詢的期限。查不到就不存，下次再試。
func (h handlers) fillCountries(ctx context.Context, rows []missingCountry, save func(context.Context, string, *string) error) {
	rows = slices.DeleteFunc(rows, func(v missingCountry) bool {
		return text(*v.country) != "" || v.ip == "" || v.ip == "unknown"
	})
	if len(rows) == 0 {
		return
	}
	ctx = context.WithoutCancel(ctx) // 查詢結果會保留一小時，使用者離開時不能存成查不到
	found := make(map[string]*string, len(rows))
	for _, v := range rows {
		found[v.ip] = new(string)
	}
	var wg sync.WaitGroup
	for ip, country := range found {
		wg.Go(func() { *country = h.d.Auth.IPCountry(ctx, ip) })
	}
	wg.Wait()
	for _, v := range rows {
		country := found[v.ip]
		if *country == "" || *country == "-" {
			continue
		}
		*v.country = country
		if err := save(ctx, v.id, country); err != nil {
			h.d.Log.Warn("登入紀錄的國家寫入失敗", "err", err)
			if store.IsUnavailable(err) {
				return
			}
		}
	}
}

// loginTargets 對應 parseLoginLogTarget：去掉空白，略過沒有識別碼的舊紀錄。
func loginTargets(ids []string) []string {
	var out []string
	for _, id := range ids {
		if id = jsin.Trim(id); id != "" && !strings.HasPrefix(id, "rid:") && !strings.HasPrefix(id, "ts:") {
			out = append(out, id)
		}
	}
	return out
}

// removeLogins 對應 deleteLoginAuditSingle：先找登入紀錄，沒有的再找登入嘗試，每個識別碼只刪一筆。
func (h handlers) removeLogins(ctx context.Context, ids []string) (deleted int64, err error) {
	err = h.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		q := dbq.New(tx)
		done, err := q.AdminDeleteLogins(ctx, ids)
		if err != nil {
			return err
		}
		rest := slices.DeleteFunc(slices.Clone(ids), func(id string) bool { return slices.Contains(done, id) })
		n, err := q.AdminDeleteLoginAttempts(ctx, rest)
		deleted = int64(len(done)) + n
		return err
	})
	return deleted, err
}

func (h handlers) deleteLogin(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ids := loginTargets([]string{r.PathValue("logId")})
	if len(ids) == 0 {
		return nil, httpapi.Reject(http.StatusBadRequest, "缺少紀錄 ID")
	}
	deleted, err := h.removeLogins(r.Context(), ids)
	if err != nil {
		return nil, err
	}
	if deleted == 0 {
		return nil, httpapi.Reject(http.StatusNotFound, "登入紀錄不存在")
	}
	h.d.Audit.SensitiveAction(r, id, "admin.login_audit.delete", "success", struct {
		LogID   string `json:"log_id"`
		Deleted int64  `json:"deleted_count"`
	}{ids[0], deleted})
	return httpapi.JSON(http.StatusOK, map[string]int64{"deleted": deleted})
}

func (h handlers) deleteLogins(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body := jsin.Read(r.Body, maxBody)
	if body["confirm"] != batchDeleteConfirm {
		return nil, httpapi.Reject(http.StatusBadRequest, "批次刪除登入紀錄需帶 confirm="+batchDeleteConfirm+" 確認參數")
	}
	raw, _ := body["ids"].([]any)
	seen, ids := map[string]bool{}, []string{}
	for _, v := range raw {
		if s := jsin.Trim(idText(v)); s != "" && !seen[s] {
			seen[s] = true
			ids = append(ids, s)
		}
	}
	if len(ids) == 0 {
		return nil, httpapi.Reject(http.StatusBadRequest, "請選擇要刪除的紀錄")
	}
	if len(ids) > batchDeleteMax {
		return nil, httpapi.Reject(http.StatusBadRequest, "單次最多刪除 500 筆登入紀錄")
	}
	deleted, err := h.removeLogins(r.Context(), loginTargets(ids))
	if err != nil {
		return nil, err
	}
	h.d.Audit.SensitiveAction(r, id, "admin.login_audit.batch_delete", "success", struct {
		Requested int   `json:"requested_count"`
		Deleted   int64 `json:"deleted_count"`
	}{len(ids), deleted})
	return httpapi.JSON(http.StatusOK, map[string]int64{"deleted": deleted})
}

// idText 對應 String(id ?? "")。jsin.String 會把 0 和 false 當成空白，這裡不會。
func idText(v any) string {
	switch x := v.(type) {
	case nil:
		return ""
	case string:
		return x
	case bool:
		return strconv.FormatBool(x)
	case float64:
		return string(store.JSNumber(x))
	}
	return "[object Object]"
}
