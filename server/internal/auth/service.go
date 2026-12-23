package auth

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"slices"
	"strings"
	"sync"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/tasks"
)

type Options struct {
	Store    *store.Store
	Env      config.Env
	Keys     keyring.Ring
	Now      func() time.Time
	Log      *slog.Logger
	HTTP     *http.Client
	Tasks    *tasks.Group
	ClientIP func(*http.Request) string
}

// Service 處理登入檢查、工作階段與登入紀錄，實作 access.Authenticator。
type Service struct {
	Options
	adminIPs []string // ADMIN_IP_ALLOWLIST
	origins  httpapi.OriginRules

	countryMu sync.Mutex
	countries map[string]cachedCountry
}

func New(o Options) *Service {
	return &Service{
		Options:   o,
		adminIPs:  ParseIPAllowlist(o.Env.Get("ADMIN_IP_ALLOWLIST")),
		origins:   httpapi.NewOriginRules(o.Env),
		countries: map[string]cachedCountry{},
	}
}

func (s *Service) nowMS() int64 { return s.Now().UnixMilli() }

// 登入檢查不通過的原因，文字與 requireAuth 相同。「未登入」和 proxy.ts 的「請先登入」是兩個訊息。
const (
	msgNoCookie = "未登入"
	msgBadToken = "登入已失效"
	msgNoUser   = "使用者不存在"
	msgDisabled = "帳號已停用，請聯繫管理員"
	msgRevoked  = "登入已失效，請重新登入"
)

// Authenticate 對應 requireAuth(request) 選帳本之前的部分。
func (s *Service) Authenticate(r *http.Request) (Identity, error) {
	token := CookieToken(r)
	if token == "" {
		return Identity{}, httpapi.Reject(http.StatusUnauthorized, msgNoCookie)
	}
	if s.origins.Blocks(r) { // 入口也檢查一次，與 Node 相同
		return Identity{}, httpapi.Reject(http.StatusForbidden, "請求來源不被允許（CSRF 防護）")
	}
	user, claims, reason, err := s.login(r.Context(), token, true)
	if err != nil {
		return Identity{}, err
	}
	if reason != "" {
		return Identity{}, s.expired(reason)
	}
	isAdmin := truthy(user.IsAdmin)
	return Identity{
		OwnerID:      user.ID,
		ActorID:      user.ID,
		Timezone:     textOr(user.Timezone, "Asia/Taipei"),
		Email:        user.Email,
		DisplayName:  user.DisplayName,
		ThemeMode:    textOr(user.ThemeMode, "system"),
		IsAdmin:      isAdmin,
		AdminRole:    AdminRole(isAdmin, text(user.AdminRole)),
		IsSuperAdmin: IsSuperAdmin(isAdmin, text(user.AdminRole)),
		SessionID:    claims.SessionID,
		TokenVersion: claims.TokenVersion,
	}, nil
}

// expired 對應 authErrorResponse：401 並清掉瀏覽器的登入 Cookie。
func (s *Service) expired(reason string) error {
	resp, err := httpapi.JSON(http.StatusUnauthorized, map[string]string{"error": reason})
	if err != nil {
		return err
	}
	ClearCookie(resp)
	return &httpapi.RejectError{Response: resp}
}

// login 依序檢查 JWT、使用者、停用、token_version 和登入紀錄。reason 不是空字串代表不通過。
// API 要檢查停用，網頁的 requireServerAuth 沒有這一步，所以用 rejectDisabled 區分。
func (s *Service) login(ctx context.Context, token string, rejectDisabled bool) (user dbq.AuthUserRow, claims *Claims, reason string, err error) {
	claims, err = s.VerifyToken(ctx, token)
	if err != nil {
		if fault := (keyError{}); errors.As(err, &fault) || ctx.Err() != nil {
			return user, nil, "", err // 查不到金鑰不是使用者的問題，不能把人登出
		}
		return user, nil, msgBadToken, nil
	}
	user, err = dbq.New(s.Store.Pool).AuthUser(ctx, claims.UserID)
	switch {
	case errors.Is(err, pgx.ErrNoRows):
		return user, nil, msgNoUser, nil
	case err != nil:
		return user, nil, "", err
	case rejectDisabled && !IsActive(user.IsActive):
		return user, nil, msgDisabled, nil
	case claims.TokenVersion != number(user.TokenVersion):
		return user, nil, msgRevoked, nil
	}
	ok, err := s.verifySession(ctx, claims.UserID, claims.SessionID, token)
	if err != nil {
		return user, nil, "", err
	}
	if !ok {
		return user, nil, msgRevoked, nil
	}
	return user, claims, "", nil
}

// CheckAdmin 對應 requireAdmin 與 requireSuperAdmin 在登入之後的檢查。
func (s *Service) CheckAdmin(r *http.Request, id Identity, super bool) error {
	if !id.IsAdmin {
		return httpapi.Reject(http.StatusForbidden, "需要管理員權限")
	}
	settings, err := s.SystemSettings(r.Context(), s.Store.Pool)
	if err != nil {
		return err
	}
	if list := settings.AdminIPAllowlist; len(list) > 0 && !slices.Contains(list, NormalizeIP(s.ClientIP(r))) {
		return httpapi.Reject(http.StatusForbidden, "此 IP 不允許存取管理員功能")
	}
	switch strings.ToUpper(r.Method) {
	case http.MethodPost, http.MethodPut, http.MethodPatch, http.MethodDelete:
		if !id.IsSuperAdmin {
			return httpapi.Reject(http.StatusForbidden, "一般管理員僅具讀取權限，無法執行此操作")
		}
	}
	if super && !id.IsSuperAdmin {
		return httpapi.Reject(http.StatusForbidden, "一般管理員無匯出/此項權限")
	}
	return nil
}
