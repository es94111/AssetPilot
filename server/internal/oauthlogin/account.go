package oauthlogin

import (
	"context"
	"errors"
	"net/http"
	"net/url"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/login"
	"github.com/es94111/AssetPilot/server/internal/store"
)

var epoch = time.Unix(0, 0)

// link 在鎖內確認這個第三方帳號沒有被別人綁定，再寫入。google_id 沒有唯一索引，
// 不上鎖的話兩個帳號可以同時綁到同一個身分。鎖的名稱與登入時相同，登入也不會同時建立另一個帳號。
// 向 Google 查證期間帳號可能已經復原，所以寫入前再確認一次登入。
func (s *Service) link(ctx context.Context, id auth.Identity, domain, providerID, takenMessage string, taken func(*dbq.Queries) (bool, error), save func(*dbq.Queries) (int64, error)) error {
	return s.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		if err := store.LockOwner(ctx, tx, domain, providerID); err != nil {
			return err
		}
		if err := auth.HoldLogin(ctx, tx, id); err != nil {
			return err
		}
		q := dbq.New(tx)
		used, err := taken(q)
		if err != nil {
			return err
		}
		if used {
			return httpapi.Reject(http.StatusBadRequest, takenMessage)
		}
		n, err := save(q)
		if err == nil && n == 0 { // 登入仍有效，使用者一定存在
			return coded(http.StatusConflict, "google_already_linked", "已綁定另一個 Google 帳號，請先解除綁定")
		}
		return err
	})
}

// linkGoogle 綁定 Google。網頁送授權碼 code，App 送 ID token credential。
//
// 已經綁定另一個 Google 帳號時要先解除，解除會確認還留有別的登入方式。
func (s *Service) linkGoogle(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ctx, body := r.Context(), jsin.Read(r.Body, maxBody)
	byCredential := jsin.Truthy(body["credential"])
	if !byCredential && !jsin.Truthy(body["code"]) {
		return nil, httpapi.Reject(http.StatusBadRequest, "缺少 Google 憑證")
	}
	if s.d.Env.Get("GOOGLE_CLIENT_ID") == "" {
		return nil, httpapi.Reject(http.StatusBadRequest, "Google SSO 未設定")
	}
	var (
		p   googleProfile
		err error
	)
	if byCredential {
		p, err = s.credentialProfile(r, body, id)
	} else {
		p, err = s.codeProfile(r, body, id)
	}
	switch {
	case errors.Is(err, errFetch) || errors.Is(err, errReply):
		return nil, httpapi.Reject(http.StatusInternalServerError, "綁定失敗："+err.Error())
	case err != nil:
		return nil, err
	case !p.verified:
		return nil, httpapi.Reject(http.StatusForbidden, msgUnverified)
	}
	err = s.link(ctx, id, "google-login", p.id, "此 Google 帳號已被其他使用者綁定",
		func(q *dbq.Queries) (bool, error) {
			return q.OauthloginGoogleTaken(ctx, dbq.OauthloginGoogleTakenParams{GoogleID: p.id, UserID: id.ActorID})
		},
		func(q *dbq.Queries) (int64, error) {
			n, err := q.OauthloginLinkGoogle(ctx, dbq.OauthloginLinkGoogleParams{GoogleID: p.id, AvatarUrl: p.picture, UserID: id.ActorID})
			if err != nil || n == 0 {
				return n, err
			}
			return n, q.AuthConfirmEmail(ctx, dbq.AuthConfirmEmailParams{Now: s.d.NowMS(), ID: id.ActorID, Email: p.email})
		})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, struct {
		Success     bool   `json:"success"`
		GoogleEmail string `json:"googleEmail,omitzero"`
		AvatarURL   string `json:"avatarUrl"`
	}{true, p.email, p.picture})
}

// codeProfile 用網頁授權視窗拿到的授權碼換取 Google 帳號資料。state 要由同一次登入為了綁定而取得。
func (s *Service) codeProfile(r *http.Request, body jsin.Body, id auth.Identity) (googleProfile, error) {
	if s.d.Env.Get("GOOGLE_CLIENT_SECRET") == "" {
		return googleProfile{}, httpapi.Reject(http.StatusBadRequest, "Google SSO 需設定 GOOGLE_CLIENT_SECRET")
	}
	redirect := jsin.Trim(jsin.String(body["redirect_uri"]))
	if !allowedRedirect(s.d.Env, redirect) {
		return googleProfile{}, coded(http.StatusBadRequest, "invalid_redirect_uri", "這個網址不能用來綁定 Google，請聯絡管理員")
	}
	entry, ok := s.google.take(body["state"])
	if !ok || !entry.linksFor(id) {
		return googleProfile{}, coded(http.StatusBadRequest, "state_mismatch", "Google 授權已失效，請重新操作")
	}
	if !entry.fresh {
		if err := login.From(s.d).RequireReauth(r, id, body); err != nil {
			return googleProfile{}, err
		}
	}
	p, err := s.exchange(r.Context(), jsin.String(body["code"]), redirect)
	// 網頁收到 401 會當成登入失效而離開頁面，這裡只是 Google 不接受授權碼。
	if rejected, ok := errors.AsType[*httpapi.RejectError](err); ok && rejected.Response.Status == http.StatusUnauthorized {
		rejected.Response.Status = http.StatusBadRequest
	}
	return p, err
}

// credentialProfile 查證 ID token。簽章由 Google 的 tokeninfo 檢查，不通過時回 400。
func (s *Service) credentialProfile(r *http.Request, body jsin.Body, id auth.Identity) (googleProfile, error) {
	if err := login.From(s.d).RequireReauth(r, id, body); err != nil {
		return googleProfile{}, err
	}
	ctx, credential := r.Context(), jsin.String(body["credential"])
	req, err := http.NewRequest(http.MethodGet, googleTokeninfoURL+"?id_token="+url.QueryEscape(credential), nil)
	if err != nil {
		return googleProfile{}, err
	}
	status, info, err := s.callJSON(ctx, req)
	invalid := httpapi.Reject(http.StatusUnauthorized, "Google 憑證驗證失敗")
	switch {
	case err != nil:
		return googleProfile{}, err
	case !succeeded(status):
		return googleProfile{}, invalid
	case info["aud"] != s.d.Env.Get("GOOGLE_CLIENT_ID"):
		return googleProfile{}, httpapi.Reject(http.StatusUnauthorized, "Google 憑證 audience 不符")
	case !googleIssued(info, s.d.Now()):
		return googleProfile{}, invalid
	}
	p := googleProfile{
		id: jsin.String(info["sub"]), email: auth.NormalizeEmail(jsin.String(info["email"])),
		picture: jsin.String(info["picture"]), verified: verified(info),
	}
	if p.id == "" {
		return googleProfile{}, invalid
	}
	return p, nil
}

// googleIssued 再檢查一次簽發者與期限。tokeninfo 已經檢查過，Node 也只依賴它，
// 所以沒有這些欄位時不拒絕。
func googleIssued(info map[string]any, now time.Time) bool {
	if iss, ok := info["iss"]; ok && iss != "https://accounts.google.com" && iss != "accounts.google.com" {
		return false
	}
	exp, ok := info["exp"]
	return !ok || jsin.Number(exp)*1000 > float64(now.UnixMilli())
}

// unlink 解除綁定。field 是成功時的欄位名稱，新舊網址不同。
func (s *Service) unlink(method login.Method, missing, field string) access.Handler {
	return func(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
		var result login.Removal
		var err error
		cfg := config.AppleLogin(s.d.Env)
		if method == login.Apple && (cfg.NativeEnabled() || cfg.WebEnabled()) {
			if err := login.From(s.d).RequireReauth(r, id, jsin.Read(r.Body, maxBody)); err != nil {
				return nil, err
			}
			result, err = login.From(s.d).RemoveAppleForSession(r.Context(), id)
		} else {
			result, err = login.From(s.d).RemoveAccountLoginMethod(r.Context(), id.ActorID, method)
		}
		switch {
		case err != nil:
			return nil, err
		case result == login.Missing:
			return nil, httpapi.Reject(http.StatusBadRequest, missing)
		case result == login.LastMethod:
			return nil, httpapi.Reject(http.StatusBadRequest, login.LastLoginMethodError)
		}
		return httpapi.JSON(http.StatusOK, map[string]bool{field: true})
	}
}
