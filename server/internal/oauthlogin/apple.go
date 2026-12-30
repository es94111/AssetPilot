package oauthlogin

import (
	"context"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"net/http"
	"net/url"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/appleauth"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/login"
	"github.com/es94111/AssetPilot/server/internal/store"
)

const appleCookie = "__Host-assetpilot_apple_txn"
const appleHome = "/dashboard"
const appleSettings = "/settings/account"

func appleError(status int, code, message string) error {
	return httpapi.RejectBody(status, struct {
		Error string `json:"error"`
		Code  string `json:"code"`
	}{message, code})
}

func appleUnavailable() error {
	return appleError(http.StatusServiceUnavailable, "apple_not_configured", "Apple 登入尚未設定")
}

func appleStateError() error {
	return appleError(http.StatusBadRequest, "state_mismatch", "Apple 授權已失效，請重新操作")
}

func appleInvalid() error {
	return appleError(http.StatusBadRequest, "invalid_apple_credential", "無法驗證 Apple 授權，請重新操作")
}

func (s *Service) appleState(r *http.Request) (*httpapi.Response, error) {
	if !config.AppleLogin(s.d.Env).NativeEnabled() {
		return nil, appleUnavailable()
	}
	entry := state{nonce: hex.EncodeToString(random())}
	switch r.URL.Query().Get("flow") {
	case "", "login":
	case "link":
		id, err := s.d.Auth.Authenticate(r)
		if err != nil {
			return nil, err
		}
		if err := login.From(s.d).RequireReauth(r, id, nil); err != nil {
			return nil, err
		}
		entry.userID, entry.sessionID = id.ActorID, id.SessionID
	default:
		return nil, appleStateError()
	}
	key, entry := s.apple.add(entry)
	return appleJSON(struct {
		State        string `json:"state"`
		BindingToken string `json:"bindingToken"`
		Nonce        string `json:"nonce"`
	}{key, entry.binding, entry.nonce})
}

func appleJSON(value any) (*httpapi.Response, error) {
	resp, err := httpapi.JSON(http.StatusOK, value)
	if err == nil {
		resp.Header.Set("Cache-Control", "no-store")
	}
	return resp, err
}

func (s *Service) nativeApple(r *http.Request, id *auth.Identity) (*httpapi.Response, error) {
	cfg := config.AppleLogin(s.d.Env)
	if !cfg.NativeEnabled() {
		return nil, appleUnavailable()
	}
	if !config.SignInOrigin(s.d.Env, r.Header) {
		return nil, httpapi.Reject(http.StatusForbidden, "不被信任的請求來源")
	}
	body := jsin.Read(r.Body, maxBody)
	flow, ok := s.apple.take(body["state"])
	if !ok || flow.web || !flow.matchesBinding(jsin.String(body["bindingToken"])) {
		return nil, appleStateError()
	}
	if id == nil {
		if flow.userID != "" {
			return nil, appleStateError()
		}
		if err := s.appleHuman(r, body); err != nil {
			return nil, err
		}
	} else if !flow.linksFor(*id) {
		return nil, appleStateError()
	}

	provider := appleauth.From(s.d)
	nonce := sha256.Sum256([]byte(flow.nonce))
	expected := hex.EncodeToString(nonce[:])
	raw, code := jsin.String(body["identityToken"]), jsin.String(body["authorizationCode"])
	claims, err := provider.Verify(r.Context(), raw, cfg.NativeID)
	if err != nil || !sameValue(claims.Nonce, expected) {
		return nil, appleInvalid()
	}
	ctx, cancel := context.WithTimeout(r.Context(), 35*time.Second)
	defer cancel()
	r = r.WithContext(ctx)
	release, err := provider.HoldSubject(ctx, claims.Subject)
	if err != nil {
		return nil, appleError(http.StatusConflict, "apple_busy", "Apple 正在處理前一次授權，請稍後再試")
	}
	defer release()
	grant, err := provider.Exchange(ctx, code, cfg.NativeID, "")
	if err != nil {
		return nil, appleInvalid()
	}
	exchanged, err := provider.Verify(r.Context(), grant.IdentityToken, cfg.NativeID)
	if err != nil || !sameValue(claims.Subject, exchanged.Subject) || exchanged.Nonce != "" && !sameValue(exchanged.Nonce, expected) {
		return nil, appleInvalid()
	}
	var renewing *auth.Identity
	if sameUser := jsin.String(body["sameUser"]); id == nil && sameUser != "" {
		current, err := s.d.Auth.Authenticate(r)
		if err != nil || current.ActorID != sameUser {
			return nil, appleStateError()
		}
		renewing = &current
	}
	return s.applyApple(r, id, renewing, cfg.NativeID, claims, grant.RefreshToken, jsin.String(body["fullName"]))
}

func (s *Service) appleLogin(r *http.Request) (*httpapi.Response, error) {
	return s.nativeApple(r, nil)
}
func (s *Service) linkApple(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	return s.nativeApple(r, &id)
}

func (s *Service) appleHuman(r *http.Request, body jsin.Body) error {
	if s.turnstile.SiteKey == "" {
		return nil
	}
	if reason := s.turnstile.Verify(r.Context(), turnstileToken(body), s.d.ClientIP(r), "login"); reason != "" {
		return s.fail(r, "apple", "", "turnstile_failed", httpapi.Reject(http.StatusForbidden, reason))
	}
	return nil
}

func (s *Service) appleStart(r *http.Request) (*httpapi.Response, error) {
	return s.startAppleWeb(r, nil, jsin.Read(r.Body, maxBody))
}

func (s *Service) linkAppleStart(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	return s.startAppleWeb(r, &id, jsin.Read(r.Body, maxBody))
}

func (s *Service) startAppleWeb(r *http.Request, id *auth.Identity, body jsin.Body) (*httpapi.Response, error) {
	cfg := config.AppleLogin(s.d.Env)
	if !cfg.WebEnabled() {
		return nil, appleUnavailable()
	}
	// 設定的回呼和發起的網頁須同源，短期 Cookie 才會送到同一站。
	if r.Header.Get("Origin") != config.WebOrigin(cfg.RedirectURI) {
		return nil, httpapi.Reject(http.StatusForbidden, "不被信任的請求來源")
	}
	entry := state{web: true, nonce: hex.EncodeToString(random()), returnTo: appleReturnTo(jsin.String(body["returnTo"]))}
	if id == nil {
		if body["renew"] == true {
			original, err := s.d.Auth.Authenticate(r)
			if err != nil {
				return nil, err
			}
			entry.userID, entry.sessionID = original.ActorID, original.SessionID
			entry.renew = true
		}
		if err := s.appleHuman(r, body); err != nil {
			return nil, err
		}
	} else {
		if err := login.From(s.d).RequireReauth(r, *id, body); err != nil {
			return nil, err
		}
		entry.userID, entry.sessionID = id.ActorID, id.SessionID
		entry.returnTo = appleSettings
	}
	key, entry := s.apple.add(entry)
	query := url.Values{"client_id": {cfg.WebID}, "redirect_uri": {cfg.RedirectURI},
		"response_type": {"code id_token"}, "response_mode": {"form_post"}, "scope": {"name email"},
		"state": {key}, "nonce": {entry.nonce}}
	resp, err := appleJSON(map[string]string{"url": appleauth.Issuer + "/auth/authorize?" + query.Encode()})
	if err == nil {
		resp.Cookies = append(resp.Cookies, appleTransactionCookie(entry.binding, int(stateTTL.Seconds())))
	}
	return resp, err
}

func appleTransactionCookie(binding string, maxAge int) *http.Cookie {
	return &http.Cookie{Name: appleCookie, Value: binding, MaxAge: maxAge,
		Path: "/", Secure: true, HttpOnly: true, SameSite: http.SameSiteNoneMode}
}

func appleReturnTo(raw string) string {
	if safe := auth.SafeReturnTo(raw); safe != "" {
		return safe
	}
	u, err := url.Parse(raw)
	if err != nil || len(raw) > 8192 || u.Host != "" || u.IsAbs() || u.User != nil || u.RawPath != "" {
		return appleHome
	}
	switch u.Path {
	case appleHome, appleSettings, "/login":
		u.Fragment = ""
		return u.RequestURI()
	default:
		return appleHome
	}
}

func (s *Service) appleCallback(r *http.Request) (*httpapi.Response, error) {
	cfg := config.AppleLogin(s.d.Env)
	if !cfg.WebEnabled() {
		return nil, appleUnavailable()
	}
	r.Body = http.MaxBytesReader(nil, r.Body, 32<<10)
	if err := r.ParseForm(); err != nil {
		return appleRedirect("/login", "failed"), nil
	}
	flow, ok := s.apple.take(r.PostForm.Get("state"))
	if !ok || !flow.web || !flow.matchesBinding(httpapi.CookieValue(r.Header, appleCookie)) {
		return appleRedirect("/login", "failed"), nil
	}
	var id, renewing *auth.Identity
	target := "/login"
	query := url.Values{}
	if flow.returnTo != appleHome && flow.returnTo != "" {
		query.Set("returnTo", flow.returnTo)
	}
	if flow.userID != "" {
		original := &auth.Identity{ActorID: flow.userID, OwnerID: flow.userID, SessionID: flow.sessionID}
		if flow.renew {
			renewing = original
			query.Set("renew", "1")
		} else {
			id = original
			target = appleSettings
			query.Del("returnTo")
		}
	}
	if len(query) > 0 {
		target += "?" + query.Encode()
	}
	if providerError := r.PostForm.Get("error"); providerError != "" {
		if providerError == "access_denied" || providerError == "user_cancelled_authorize" {
			return appleRedirect(target, "cancelled"), nil
		}
		return appleRedirect(target, "failed"), nil
	}

	provider := appleauth.From(s.d)
	code := r.PostForm.Get("code")
	codeHash := sha256.Sum256([]byte(code))
	claims, err := provider.Verify(r.Context(), r.PostForm.Get("id_token"), cfg.WebID)
	if err != nil || code == "" || !sameValue(claims.Nonce, flow.nonce) ||
		!sameValue(claims.CodeHash, base64.RawURLEncoding.EncodeToString(codeHash[:len(codeHash)/2])) {
		return appleRedirect(target, "failed"), nil
	}
	ctx, cancel := context.WithTimeout(r.Context(), 35*time.Second)
	defer cancel()
	r = r.WithContext(ctx)
	release, err := provider.HoldSubject(ctx, claims.Subject)
	if err != nil {
		return appleRedirect(target, "failed"), nil
	}
	defer release()
	grant, err := provider.Exchange(ctx, code, cfg.WebID, cfg.RedirectURI)
	if err != nil {
		return appleRedirect(target, "failed"), nil
	}
	exchanged, err := provider.Verify(ctx, grant.IdentityToken, cfg.WebID)
	if err != nil || !sameValue(exchanged.Subject, claims.Subject) ||
		exchanged.Nonce != "" && !sameValue(exchanged.Nonce, flow.nonce) {
		return appleRedirect(target, "failed"), nil
	}

	// Apple 只會在第一次同意時附帶姓名，作為可修改的顯示名稱。
	var appleUser struct {
		Name struct {
			FirstName string `json:"firstName"`
			LastName  string `json:"lastName"`
		} `json:"name"`
	}
	_ = json.Unmarshal([]byte(r.PostForm.Get("user")), &appleUser)
	name := strings.TrimSpace(appleUser.Name.FirstName + " " + appleUser.Name.LastName)
	account, err := s.applyApple(r, id, renewing, cfg.WebID, claims, grant.RefreshToken, name)
	if err != nil {
		return appleRedirect(target, appleWebError(err)), nil
	}
	redirect := appleRedirect(flow.returnTo, "")
	if id != nil {
		redirect = appleRedirect(appleSettings+"?appleLinked=1", "")
	}
	redirect.Cookies = append(redirect.Cookies, account.Cookies...)
	return redirect, nil
}

func appleRedirect(path, reason string) *httpapi.Response {
	u, _ := url.Parse(appleReturnTo(path))
	values := u.Query()
	values.Del("appleError")
	if reason != "" {
		values.Set("appleError", reason)
	}
	u.RawQuery = values.Encode()
	resp := httpapi.Empty(http.StatusSeeOther)
	resp.Header.Set("Location", u.RequestURI())
	resp.Header.Set("Cache-Control", "no-store")
	resp.Cookies = append(resp.Cookies, appleTransactionCookie("", -1))
	return resp
}

func appleWebError(err error) string {
	var problem *httpapi.RejectError
	if !errors.As(err, &problem) {
		return "failed"
	}
	var body struct {
		Code string `json:"code"`
	}
	if json.Unmarshal(problem.Response.Body, &body) != nil {
		return "failed"
	}
	switch body.Code {
	case "apple_explicit_link_required":
		return "link_required"
	case "account_mismatch":
		return "wrong_account"
	case "apple_registration_unavailable":
		return "registration_unavailable"
	default:
		return "failed"
	}
}

func sameValue(actual, expected string) bool {
	return expected != "" && subtle.ConstantTimeCompare([]byte(actual), []byte(expected)) == 1
}

func (s *Service) applyApple(r *http.Request, id, renewing *auth.Identity, clientID string, claims appleauth.Claims, token, name string) (*httpapi.Response, error) {
	ctx := r.Context()
	secret, err := appleauth.From(s.d).EncryptGrant(token)
	if err != nil {
		return nil, appleError(http.StatusServiceUnavailable, "apple_grant_unavailable", "暫時無法儲存 Apple 授權")
	}
	if id != nil {
		err := s.d.Store.InTx(ctx, func(tx pgx.Tx) error {
			if err := store.LockOwner(ctx, tx, "apple-login", claims.Subject); err != nil {
				return err
			}
			q := dbq.New(tx)
			if _, err := q.LoginLockUser(ctx, id.ActorID); err != nil {
				return err
			}
			if err := s.holdAppleSession(ctx, tx, *id); err != nil {
				return err
			}
			taken, err := q.AppleSubjectTaken(ctx, dbq.AppleSubjectTakenParams{Subject: claims.Subject, UserID: id.ActorID})
			if err != nil {
				return err
			}
			if taken {
				return appleError(http.StatusConflict, "apple_in_use", "此 Apple 帳號已被其他使用者綁定")
			}
			if err := bindApple(ctx, tx, id.ActorID, claims.Subject, clientID, secret); err != nil {
				return err
			}
			return s.confirmApple(ctx, tx, id.ActorID, claims)
		})
		if err != nil {
			return nil, err
		}
		return appleJSON(map[string]bool{"success": true})
	}

	return s.signIn(r, "apple", func(ctx context.Context, tx pgx.Tx) (dbq.User, *refusal, error) {
		if err := store.LockOwner(ctx, tx, "apple-login", claims.Subject); err != nil {
			return dbq.User{}, nil, err
		}
		users, err := dbq.New(tx).AppleUsersBySubject(ctx, claims.Subject)
		if err != nil {
			return dbq.User{}, nil, err
		}
		if len(users) > 1 {
			return dbq.User{}, conflict("", "apple_duplicate_link", "Apple 登入綁定需要管理員確認"), nil
		}
		if len(users) == 1 {
			user := users[0]
			if renewing != nil {
				if user.ID != renewing.ActorID {
					return dbq.User{}, conflict("", "account_mismatch", "請使用目前帳號的 Apple 登入方式"), nil
				}
				if err := s.holdAppleSession(ctx, tx, *renewing); err != nil {
					return dbq.User{}, nil, err
				}
			}
			if auth.IsActive(user.IsActive) {
				err = errors.Join(appleauth.SaveGrant(ctx, tx, user.ID, clientID, claims.Subject, secret), s.confirmApple(ctx, tx, user.ID, claims))
			}
			return user, nil, err
		}
		if renewing != nil {
			return dbq.User{}, conflict("", "account_mismatch", "請使用目前帳號的 Apple 登入方式"), nil
		}
		email := auth.NormalizeEmail(claims.Email)
		if email == "" || !claims.VerifiedEmail() || lookalike(claims.Email) {
			return dbq.User{}, conflict("", "apple_email_unverified", "Apple 未提供已驗證的電子郵件"), nil
		}
		if err := lockRegistration(ctx, tx); err != nil {
			return dbq.User{}, nil, err
		}
		_, err = dbq.New(tx).OauthloginUserByEmail(ctx, email)
		if err == nil {
			return dbq.User{}, conflict(email, "apple_explicit_link_required", "這個電子郵件已有帳號，請用原本的方式登入，再從設定綁定 Apple"), nil
		}
		if !errors.Is(err, pgx.ErrNoRows) {
			return dbq.User{}, nil, err
		}
		name = strings.TrimSpace(name)
		if len(name) > 256 {
			name = ""
		}
		user, denied, err := s.create(ctx, tx, newUser{email: email, name: name})
		if denied != nil {
			denied.err = appleError(http.StatusForbidden, "apple_registration_unavailable", "目前無法使用此 Apple 帳號註冊，請聯繫管理員")
		}
		if err != nil || denied != nil {
			return user, denied, err
		}
		if err := bindApple(ctx, tx, user.ID, claims.Subject, clientID, secret); err != nil {
			return dbq.User{}, nil, err
		}
		user.AppleID = &claims.Subject
		return user, nil, nil
	})
}

func (s *Service) confirmApple(ctx context.Context, tx pgx.Tx, userID string, claims appleauth.Claims) error {
	if !claims.VerifiedEmail() || lookalike(claims.Email) {
		return nil
	}
	return auth.ConfirmEmail(ctx, tx, userID, claims.Email, s.d.NowMS())
}

func (s *Service) holdAppleSession(ctx context.Context, tx pgx.Tx, id auth.Identity) error {
	if err := auth.HoldLogin(ctx, tx, id); err != nil {
		return err
	}
	session, err := dbq.New(tx).AuthSession(ctx, dbq.AuthSessionParams{ID: id.SessionID, UserID: id.ActorID})
	if err != nil {
		return err
	}
	if !s.d.Auth.SessionFresh(session.ExpiresAt, session.LastSeenAt) {
		return appleStateError()
	}
	return nil
}

func bindApple(ctx context.Context, tx pgx.Tx, userID, sub, clientID, secret string) error {
	updated, err := dbq.New(tx).AppleBind(ctx, dbq.AppleBindParams{Subject: sub, UserID: userID})
	if err != nil {
		return err
	}
	if updated != 1 {
		return appleError(http.StatusConflict, "apple_already_linked", "已綁定其他 Apple 帳號，請先解除綁定")
	}
	return appleauth.SaveGrant(ctx, tx, userID, clientID, sub, secret)
}
