package auth

import (
	"context"
	"net/http"
	"strings"
	"time"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/jsin"
)

// LoginUser 是登入紀錄需要的使用者資料。
type LoginUser struct {
	ID, Email string
	IsAdmin   bool
}

// LoginRecord 是登入成功後回給使用者的 currentLogin。
type LoginRecord struct {
	ID           string `json:"id"`
	LoginAt      int64  `json:"loginAt"`
	IPAddress    string `json:"ipAddress"`
	LoginMethod  string `json:"loginMethod"`
	IsAdminLogin bool   `json:"isAdminLogin"`
}

// RecordLogin 對應 recordLoginAudit。
//
// 一律用連線池寫入，請在登入的交易完成之後呼叫。國家在背景補上，若紀錄還沒提交就會更新不到。
func (s *Service) RecordLogin(ctx context.Context, r *http.Request, user LoginUser, method string) (*LoginRecord, error) {
	if user.ID == "" {
		return nil, nil
	}
	out := &LoginRecord{
		ID: ids.New(), LoginAt: s.nowMS(), IPAddress: s.ClientIP(r),
		LoginMethod: loginMethod(method), IsAdminLogin: user.IsAdmin,
	}
	country, ua, device, admin := headerCountry(r), httpapi.UserAgent(r.Header), httpapi.AppDeviceID(r.Header), flag(user.IsAdmin)
	ctx, cancel := auditContext(ctx)
	defer cancel()
	err := dbq.New(s.Store.Pool).AuthInsertLoginAudit(ctx, dbq.AuthInsertLoginAuditParams{
		ID: out.ID, UserID: user.ID, Email: NormalizeEmail(user.Email), LoginAt: out.LoginAt, IpAddress: out.IPAddress,
		LoginMethod: &out.LoginMethod, IsAdminLogin: &admin, Country: country, UserAgent: &ua, DeviceID: &device,
	})
	if err != nil {
		return nil, err
	}
	if country == nil {
		s.Tasks.Go("login-audit-country", func(ctx context.Context) error {
			found := s.IPCountry(ctx, out.IPAddress)
			return dbq.New(s.Store.Pool).AuthSetLoginAuditCountry(ctx, dbq.AuthSetLoginAuditCountryParams{Country: &found, ID: out.ID})
		})
	}
	return out, nil
}

// LoginAttempt 是一次登入嘗試。User 可以是 nil，Email 是空字串時使用 User 的信箱。
type LoginAttempt struct {
	User          *LoginUser
	Email         string
	Method        string
	Success       bool
	FailureReason string
}

// RecordLoginAttempt 對應 recordLoginAttempt。和 RecordLogin 相同，請在交易之外呼叫。
func (s *Service) RecordLoginAttempt(ctx context.Context, r *http.Request, a LoginAttempt) error {
	user := LoginUser{}
	if a.User != nil {
		user = *a.User
	}
	if a.Email == "" {
		a.Email = user.Email
	}
	reason := ""
	if !a.Success {
		if reason = a.FailureReason; reason == "" {
			reason = "unknown"
		}
		reason = strings.ToLower(jsin.Trim(reason))
	}
	id, method, ip := ids.New(), loginMethod(a.Method), s.ClientIP(r)
	country, ua, device := headerCountry(r), httpapi.UserAgent(r.Header), httpapi.AppDeviceID(r.Header)
	admin, success := flag(user.IsAdmin), flag(a.Success)
	ctx, cancel := auditContext(ctx)
	defer cancel()
	err := dbq.New(s.Store.Pool).AuthInsertLoginAttempt(ctx, dbq.AuthInsertLoginAttemptParams{
		ID: id, UserID: &user.ID, Email: NormalizeEmail(a.Email), LoginAt: s.nowMS(), IpAddress: ip,
		LoginMethod: &method, IsAdminLogin: &admin, IsSuccess: &success, FailureReason: &reason,
		Country: country, UserAgent: &ua, DeviceID: &device,
	})
	if err != nil {
		return err
	}
	if country == nil {
		s.Tasks.Go("login-attempt-country", func(ctx context.Context) error {
			found := s.IPCountry(ctx, ip)
			return dbq.New(s.Store.Pool).AuthSetLoginAttemptCountry(ctx, dbq.AuthSetLoginAttemptCountryParams{Country: &found, ID: id})
		})
	}
	return nil
}

// auditContext 讓紀錄不跟著請求取消。否則送出登入後立刻斷線，就能不留下失敗紀錄。
func auditContext(ctx context.Context) (context.Context, context.CancelFunc) {
	return context.WithTimeout(context.WithoutCancel(ctx), 5*time.Second)
}

func loginMethod(method string) string {
	if method == "" {
		method = "password"
	}
	return strings.ToLower(jsin.Trim(method))
}

func flag(v bool) int64 {
	if v {
		return 1
	}
	return 0
}
