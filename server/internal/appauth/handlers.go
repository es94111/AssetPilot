package appauth

import (
	"errors"
	"mime"
	"net/http"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
)

// Register 登記 login 群組裡的 App 登入票券與完整性檢查代碼。
func Register(rt *httpapi.Router, d *core.Deps) {
	s := From(d)
	rt.API("login", "POST /api/app/auth-ticket", d.Access.User(s.create))
	rt.API("login", "POST /api/app/auth-ticket/exchange", s.exchange)
	rt.API("login", "GET /api/app/integrity/nonce", s.nonce)
}

func (s *Service) nonce(*http.Request) (*httpapi.Response, error) {
	resp, err := httpapi.JSON(http.StatusOK, map[string]string{"nonce": s.IssueNonce()})
	if err == nil {
		resp.Header.Set("Cache-Control", "no-store")
	}
	return resp, err
}

// create 發出票券給網頁，再由網頁用自訂網址交回 App。票券綁定發起登入的那個 App。
func (s *Service) create(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	device := r.URL.Query().Get("deviceNonce")
	if device == "" {
		return nil, httpapi.Reject(http.StatusBadRequest, "缺少 deviceNonce，無法建立 App 登入憑證")
	}
	return httpapi.JSON(http.StatusOK, map[string]string{"ticket": s.issueTicket(id, device)})
}

// exchange 用票券換取登入。只收 JSON 可以擋掉其他網站用表單送來的請求；
// 來源的檢查見 config.SignInOrigin。
func (s *Service) exchange(r *http.Request) (*httpapi.Response, error) {
	mediaType, _, err := mime.ParseMediaType(httpapi.Header(r.Header, "Content-Type"))
	if len(r.Header.Values("Content-Type")) != 1 || err != nil || mediaType != "application/json" {
		return nil, httpapi.Reject(http.StatusUnsupportedMediaType, "不支援的請求格式")
	}
	if !config.SignInOrigin(s.d.Env, r.Header) {
		return nil, httpapi.Reject(http.StatusForbidden, "不被信任的請求來源")
	}
	body := jsin.Read(r.Body, 10<<20)
	id, _ := body["ticket"].(string)
	device, _ := body["deviceNonce"].(string)
	expired := httpapi.Reject(http.StatusUnauthorized, "App 登入憑證已過期或無效")
	t, ok := s.consumeTicket(id, device)
	if !ok {
		return nil, expired
	}

	ctx := r.Context()
	user, err := dbq.New(s.d.Store.Pool).AppauthUser(ctx, t.userID)
	switch {
	case errors.Is(err, pgx.ErrNoRows):
		return nil, httpapi.Reject(http.StatusUnauthorized, "使用者不存在")
	case err != nil:
		return nil, err
	case !auth.IsActive(user.IsActive):
		return nil, httpapi.Reject(http.StatusForbidden, "帳號已停用，請聯繫管理員")
	}
	var version int64
	if user.TokenVersion != nil {
		version = *user.TokenVersion
	}
	// 發出票券之後登入已經撤銷（例如登出所有裝置、復原帳號），票券也跟著失效。Node 沒有檢查。
	active, err := s.d.Auth.SessionActive(ctx, t.userID, t.sessionID)
	if err != nil {
		return nil, err
	}
	if !active || version != t.tokenVersion {
		return nil, expired
	}
	signer, err := s.d.Auth.Signer(ctx) // 會查資料庫，要在交易之前取得
	if err != nil {
		return nil, err
	}
	// 先建立登入再寫紀錄，沒有成功的登入才不會留下成功紀錄。
	var session auth.Session
	err = s.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		// 上面檢查完才復原帳號的，也不能換到新的登入。
		if active, err = auth.HoldSession(ctx, tx, t.userID, t.sessionID); err != nil || !active {
			return err
		}
		q := dbq.New(tx)
		loginAt, err := q.LoginSessionStartedAt(ctx, dbq.LoginSessionStartedAtParams{ID: t.sessionID, UserID: t.userID})
		if err != nil {
			return err
		}
		session, err = signer.ContinueSession(ctx, tx, r, user.ID, version, loginAt)
		return err
	})
	if err != nil {
		return nil, err
	}
	if !active {
		return nil, expired
	}
	login := auth.LoginUser{ID: user.ID, Email: user.Email, IsAdmin: user.IsAdmin != nil && *user.IsAdmin != 0}
	record, err := s.d.Auth.RecordLogin(ctx, r, login, "passkey")
	if err != nil {
		return nil, err
	}
	if err := s.d.Auth.RecordLoginAttempt(ctx, r, auth.LoginAttempt{User: &login, Method: "passkey", Success: true}); err != nil {
		return nil, err
	}
	resp, err := httpapi.JSON(http.StatusOK, struct {
		User         auth.PublicUser   `json:"user"`
		CurrentLogin *auth.LoginRecord `json:"currentLogin"`
	}{auth.FormatUser(user), record})
	if err != nil {
		return nil, err
	}
	s.d.Auth.SetCookie(resp, session.Token)
	return resp, nil
}
