package oauthlogin

import (
	"context"
	"errors"
	"net/http"
	"net/url"
	"slices"
	"strings"
	"unicode/utf8"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/appauth"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/store"
)

const (
	googleTokenURL     = "https://oauth2.googleapis.com/token"
	googleUserinfoURL  = "https://www.googleapis.com/oauth2/v3/userinfo"
	googleTokeninfoURL = "https://oauth2.googleapis.com/tokeninfo"
)

const msgUnverified = "這個 Google 帳號的 Email 還沒有驗證，請先到 Google 完成驗證"

type googleProfile struct {
	id, email, name, picture string
	verified                 bool
}

// allowedRedirect 對應 isAllowedGoogleRedirectUri，結尾有沒有斜線都算相同。
func allowedRedirect(env config.Env, uri string) bool {
	if uri == "" {
		return false
	}
	var allowed []string
	if origin := config.AppOrigin(env); origin != "" {
		allowed = append(allowed, origin, origin+"/", origin+"/app/google-callback")
	}
	if !env.Production() {
		port := env.Get("PORT")
		if port == "" {
			port = "3000"
		}
		allowed = append(allowed, "http://localhost:"+port, "http://localhost:"+port+"/")
	}
	for item := range strings.SplitSeq(env.Get("GOOGLE_OAUTH_REDIRECT_URIS"), ",") {
		if item = jsin.Trim(item); item != "" {
			allowed = append(allowed, item)
		}
	}
	stripped := strings.TrimSuffix(uri, "/")
	return slices.ContainsFunc(allowed, func(item string) bool {
		return item == uri || item == stripped || item == stripped+"/"
	})
}

func (s *Service) googleLogin(r *http.Request) (*httpapi.Response, error) {
	ctx, body := r.Context(), jsin.Read(r.Body, maxBody)
	redirect := jsin.Trim(jsin.String(body["redirect_uri"]))
	redirectOK := allowedRedirect(s.d.Env, redirect)
	// 有人只在 GOOGLE_OAUTH_REDIRECT_URIS 設定第二個網域，所以和已允許的轉址相同來源也可以。
	// App 會帶自己連線的網址當作 Origin，轉址也用同一個網址，同樣從這裡通過。
	sameSite := redirectOK && httpapi.Header(r.Header, "Origin") == config.WebOrigin(redirect)
	if !sameSite && !config.SignInOrigin(s.d.Env, r.Header) {
		return nil, httpapi.Reject(http.StatusForbidden, "不被信任的請求來源")
	}
	if !jsin.Truthy(body["code"]) {
		return nil, httpapi.Reject(http.StatusBadRequest, "invalid_code")
	}
	if !redirectOK {
		return nil, s.fail(r, "google", "", "invalid_redirect_uri", httpapi.Reject(http.StatusBadRequest, "invalid_redirect_uri"))
	}
	if s.turnstile.SiteKey != "" {
		if reason := s.turnstile.Verify(ctx, turnstileToken(body), s.d.ClientIP(r), "login"); reason != "" {
			return nil, s.fail(r, "google", "", "turnstile_failed", httpapi.Reject(http.StatusForbidden, reason))
		}
	}
	entry, ok := s.google.take(body["state"])
	if !ok {
		return nil, httpapi.Reject(http.StatusBadRequest, "state_mismatch")
	}
	binding := httpapi.CookieValue(r.Header, googleCookie)
	if v := body["bindingToken"]; jsin.Truthy(v) { // App 沒有 Cookie，從本文送來
		binding = jsin.String(v)
	}
	if !entry.boundTo(binding) {
		return nil, s.fail(r, "google", "", "binding_mismatch", httpapi.Reject(http.StatusBadRequest, "state_mismatch"))
	}
	if s.d.Env.Get("GOOGLE_CLIENT_ID") == "" {
		return nil, httpapi.Reject(http.StatusBadRequest, "Google SSO 未設定")
	}
	if s.d.Env.Get("GOOGLE_CLIENT_SECRET") == "" {
		return nil, httpapi.Reject(http.StatusBadRequest, "Google SSO 需設定 GOOGLE_CLIENT_SECRET")
	}
	if err := s.checkIntegrity(r, body); err != nil {
		return nil, err
	}
	profile, err := s.exchange(ctx, jsin.String(body["code"]), redirect)
	if err != nil {
		if errors.Is(err, errFetch) || errors.Is(err, errReply) {
			err = httpapi.Reject(http.StatusInternalServerError, "Google 登入失敗："+err.Error())
		}
		return nil, err
	}
	resp, err := s.signIn(r, "google", func(ctx context.Context, tx pgx.Tx) (dbq.User, *refusal, error) {
		return s.googleUser(ctx, tx, profile, jsin.String(body["sameUser"]))
	})
	if err != nil {
		return nil, err
	}
	// Next.js 的 cookies.delete 只送 Path 和過去的 Expires。
	// nosemgrep: go.lang.security.audit.net.cookie-missing-httponly.cookie-missing-httponly, go.lang.security.audit.net.cookie-missing-secure.cookie-missing-secure -- 這是清除 Cookie，沒有內容，屬性和 Next.js 相同
	expired := &http.Cookie{Name: googleCookie, Path: "/", Expires: epoch}
	resp.Cookies = slices.Insert(resp.Cookies, 0, expired)
	return resp, nil
}

// checkIntegrity 在 App 帶有 Play Integrity 的 token 時檢查，預設只記錄不擋。
func (s *Service) checkIntegrity(r *http.Request, body jsin.Body) error {
	integrity, token := appauth.From(s.d), jsin.String(body["integrityToken"])
	if token == "" || !integrity.Configured() {
		return nil
	}
	check := appauth.IntegrityCheck{Token: token, Context: "google", Request: r}
	if nonce := jsin.String(body["integrityNonce"]); integrity.ConsumeNonce(nonce) {
		check.ExpectedNonce = nonce
	} else {
		check.InvalidNonce = true
	}
	if !integrity.Verify(r.Context(), check).OK && integrity.Enforced() {
		return httpapi.Reject(http.StatusForbidden, "裝置完整性驗證未通過，請於 Google Play 安裝的官方 App 重試")
	}
	return nil
}

// exchange 用授權碼換取使用者資料。網頁送來的 redirect_uri 結尾斜線可能和 Google 後台登記的不同，
// 所以兩種寫法各試一次。
func (s *Service) exchange(ctx context.Context, code, redirect string) (googleProfile, error) {
	other := redirect + "/"
	if v, ok := strings.CutSuffix(redirect, "/"); ok {
		other = v
	}
	var token map[string]any
	var accessToken string
	ok := false
	for _, uri := range []string{redirect, other} {
		form := url.Values{
			"code": {code}, "client_id": {s.d.Env.Get("GOOGLE_CLIENT_ID")}, "client_secret": {s.d.Env.Get("GOOGLE_CLIENT_SECRET")},
			"redirect_uri": {uri}, "grant_type": {"authorization_code"},
		}
		req, err := http.NewRequest(http.MethodPost, googleTokenURL, strings.NewReader(form.Encode()))
		if err != nil {
			return googleProfile{}, err
		}
		req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
		status, reply, err := s.callJSON(ctx, req)
		if err != nil {
			return googleProfile{}, err
		}
		token = reply
		idToken, _ := reply["id_token"].(string)
		accessToken, _ = reply["access_token"].(string)
		if ok = succeeded(status) && idToken != "" && accessToken != ""; ok {
			break
		}
	}
	if !ok {
		reason := jsin.String(token["error_description"])
		if reason == "" {
			reason = jsin.String(token["error"])
		}
		if reason == "" {
			reason = "未知錯誤"
		}
		return googleProfile{}, httpapi.Reject(http.StatusUnauthorized, "Google 授權碼交換失敗："+reason)
	}
	req, err := http.NewRequest(http.MethodGet, googleUserinfoURL, nil)
	if err != nil {
		return googleProfile{}, err
	}
	req.Header.Set("Authorization", "Bearer "+accessToken)
	status, info, err := s.callJSON(ctx, req)
	if err != nil {
		return googleProfile{}, err
	}
	p := googleProfile{
		id: jsin.String(info["sub"]), email: auth.NormalizeEmail(jsin.String(info["email"])),
		name: jsin.String(info["name"]), picture: jsin.String(info["picture"]), verified: verified(info),
	}
	// 沒有 sub 時不能繼續：沒綁定 Google 的帳號，google_id 就是空字串。
	if !succeeded(status) || p.email == "" || p.id == "" {
		return googleProfile{}, httpapi.Reject(http.StatusBadRequest, "無法取得 Google 帳號 Email")
	}
	if p.name == "" {
		p.name = localPart(p.email)
	}
	if p.name == "" {
		p.name = "Google User"
	}
	return p, nil
}

// verified 表示 Google 確認過這個信箱屬於本人。旗標有的端點送布林值，有的送文字。
func verified(info map[string]any) bool {
	return !lookalike(jsin.String(info["email"])) && strings.ToLower(jsin.String(info["email_verified"])) == "true"
}

// lookalike 找出轉小寫後會變成另一個信箱的寫法，Google 與 Apple 都把這種信箱當成沒有驗證。
//
// 信箱轉小寫後會拿來找既有帳號與帳本邀請。有些字元轉小寫會變成英文字母，例如克耳文符號 K（U+212A）變成 k，
// 別人就能用看起來相同的信箱登入。
func lookalike(email string) bool {
	for _, r := range email {
		if r >= utf8.RuneSelf && strings.ContainsFunc(auth.NormalizeEmail(string(r)), func(r rune) bool { return r < utf8.RuneSelf }) {
			return true
		}
	}
	return false
}

// googleUser 找出、更新或建立 Google 登入的帳號。
//
// same 是 App 重新確認身分時，現在登入的使用者 ID。選到別的 Google 帳號時只拒絕，
// 不登入那個帳號，也不替沒用過的 Google 帳號建立新帳號。它只會讓登入變少，不會讓誰多登入。
func (s *Service) googleUser(ctx context.Context, tx pgx.Tx, p googleProfile, same string) (dbq.User, *refusal, error) {
	if err := store.LockOwner(ctx, tx, "google-login", p.id); err != nil {
		return dbq.User{}, nil, err
	}
	user, refused, err := findGoogle(ctx, tx, p)
	if same != "" && (errors.Is(err, pgx.ErrNoRows) || err == nil && refused == nil && user.ID != same) {
		return dbq.User{}, conflict(p.email, "other_account", "這個 Google 帳號不是現在登入的帳號"), nil
	}
	if errors.Is(err, pgx.ErrNoRows) {
		if err := lockRegistration(ctx, tx); err != nil {
			return dbq.User{}, nil, err
		}
		user, refused, err = findGoogle(ctx, tx, p)
		if errors.Is(err, pgx.ErrNoRows) {
			return s.create(ctx, tx, newUser{email: p.email, name: p.name, googleID: p.id, avatar: p.picture})
		}
	}
	if err != nil || refused != nil {
		return dbq.User{}, refused, err
	}
	changed := false
	if value(user.GoogleID) == "" {
		user.GoogleID, changed = &p.id, true
	}
	if value(user.HasPassword) != 0 { // 密碼登入已停用
		user.HasPassword, changed = new(int64), true
	}
	if p.picture != "" && p.picture != value(user.AvatarUrl) {
		user.AvatarUrl, changed = &p.picture, true
	}
	if defaultName(user) && p.name != user.DisplayName {
		user.DisplayName, changed = p.name, true
	}
	if changed {
		err = dbq.New(tx).OauthloginUpdateGoogleUser(ctx, dbq.OauthloginUpdateGoogleUserParams{
			GoogleID: user.GoogleID, HasPassword: user.HasPassword, AvatarUrl: user.AvatarUrl, DisplayName: user.DisplayName, ID: user.ID,
		})
	}
	if err == nil && p.verified {
		err = auth.ConfirmEmail(ctx, tx, user.ID, p.email, s.d.NowMS())
	}
	return user, nil, err
}

// findGoogle 先找綁定的帳號，再用信箱找。
//
// 任何人都能用別人的信箱註冊 Google 帳號而不完成驗證，所以沒驗證的信箱只能拒絕，否則會直接登入別人的帳號。
// 這時還沒有用信箱查詢，有沒有註冊的回應完全相同，不能拿來試探別人有沒有帳號。
// 信箱換手後，新的主人也會有同一個信箱但不同的 Google 帳號，所以已連結別的 Google 帳號時也要拒絕。
//
// google-login 的鎖依 Google 帳號區分，兩個 Google 帳號以同一個信箱同時登入時各拿各的鎖。
// 擋住它們的是 OauthloginUserByEmail 的 FOR UPDATE：後到的人會等先到的人提交，再讀到新的 google_id。
func findGoogle(ctx context.Context, tx pgx.Tx, p googleProfile) (dbq.User, *refusal, error) {
	q := dbq.New(tx)
	user, err := q.OauthloginUserByGoogle(ctx, p.id)
	if !errors.Is(err, pgx.ErrNoRows) {
		return user, nil, err
	}
	if !p.verified {
		return dbq.User{}, &refusal{p.email, "email_unverified", httpapi.Reject(http.StatusForbidden, msgUnverified)}, nil
	}
	user, err = q.OauthloginUserByEmail(ctx, p.email)
	switch {
	case err != nil:
		return dbq.User{}, nil, err
	case value(user.GoogleID) != "":
		return dbq.User{}, conflict(p.email, "google_account_mismatch",
			"這個信箱的帳號已連結另一個 Google 帳號，請用原本的 Google 帳號或 Passkey 登入，再到「帳號設定」更換。"), nil
	}
	return user, nil, nil
}
