package oauthlogin

import (
	"context"
	"net/http"
	"net/url"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/login"
	"github.com/es94111/AssetPilot/server/internal/store"
)

var epoch = time.Unix(0, 0)

// link 在鎖內確認這個第三方帳號沒有被別人綁定，再寫入。google_id 與 apple_id 沒有唯一索引，
// 不上鎖的話兩個帳號可以同時綁到同一個身分。鎖的名稱與登入時相同，登入也不會同時建立另一個帳號。
func (s *Service) link(ctx context.Context, domain, providerID, takenMessage string, taken func(*dbq.Queries) (bool, error), save func(*dbq.Queries) (int64, error)) error {
	return s.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		if err := store.LockOwner(ctx, tx, domain, providerID); err != nil {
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
		if err == nil && n == 0 {
			return httpapi.Reject(http.StatusNotFound, "使用者不存在")
		}
		return err
	})
}

func (s *Service) linkGoogle(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ctx, credential := r.Context(), jsin.Read(r.Body, maxBody)["credential"]
	if !jsin.Truthy(credential) {
		return nil, httpapi.Reject(http.StatusBadRequest, "缺少 Google 憑證")
	}
	clientID := s.d.Env.Get("GOOGLE_CLIENT_ID")
	if clientID == "" {
		return nil, httpapi.Reject(http.StatusBadRequest, "Google SSO 未設定")
	}
	// 簽章由 Google 的 tokeninfo 檢查，不通過時回 400。
	req, err := http.NewRequest(http.MethodGet, googleTokeninfoURL+"?id_token="+url.QueryEscape(jsin.String(credential)), nil)
	if err != nil {
		return nil, err
	}
	status, info, err := s.callJSON(ctx, req)
	invalid := httpapi.Reject(http.StatusUnauthorized, "Google 憑證驗證失敗")
	switch {
	case err != nil:
		return nil, httpapi.Reject(http.StatusInternalServerError, "綁定失敗："+err.Error())
	case !succeeded(status):
		return nil, invalid
	case info["aud"] != clientID:
		return nil, httpapi.Reject(http.StatusUnauthorized, "Google 憑證 audience 不符")
	case !googleIssued(info, s.d.Now()):
		return nil, invalid
	}
	googleID, picture := jsin.String(info["sub"]), jsin.String(info["picture"])
	if googleID == "" {
		return nil, invalid
	}
	err = s.link(ctx, "google-login", googleID, "此 Google 帳號已被其他使用者綁定",
		func(q *dbq.Queries) (bool, error) {
			return q.OauthloginGoogleTaken(ctx, dbq.OauthloginGoogleTakenParams{GoogleID: googleID, UserID: id.ActorID})
		},
		func(q *dbq.Queries) (int64, error) {
			return q.OauthloginLinkGoogle(ctx, dbq.OauthloginLinkGoogleParams{GoogleID: googleID, AvatarUrl: picture, UserID: id.ActorID})
		})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, struct {
		Success     bool   `json:"success"`
		GoogleEmail string `json:"googleEmail,omitzero"`
		AvatarURL   string `json:"avatarUrl"`
	}{true, auth.NormalizeEmail(jsin.String(info["email"])), picture})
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

// linkApple 只接受同一個人用 flow=link 取得的 state，別人的 state 或登入流程的 state 都不能用。
func (s *Service) linkApple(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ctx, body := r.Context(), jsin.Read(r.Body, maxBody)
	if !jsin.Truthy(body["identityToken"]) {
		return nil, httpapi.Reject(http.StatusBadRequest, "缺少 Apple 身分憑證")
	}
	entry, ok := s.apple.take(body["state"])
	if !ok || entry.linkFor == "" || entry.linkFor != id.ActorID || !entry.boundTo(jsin.String(body["bindingToken"])) {
		return nil, httpapi.Reject(http.StatusBadRequest, "state_mismatch")
	}
	claims, err := s.verifyApple(ctx, body["identityToken"], entry.nonce)
	if err != nil {
		return nil, httpapi.Reject(http.StatusUnauthorized, err.Error())
	}
	err = s.link(ctx, "apple-login", claims.sub, "此 Apple 帳號已被其他使用者綁定",
		func(q *dbq.Queries) (bool, error) {
			return q.OauthloginAppleTaken(ctx, dbq.OauthloginAppleTakenParams{AppleID: claims.sub, UserID: id.ActorID})
		},
		func(q *dbq.Queries) (int64, error) {
			return q.OauthloginLinkApple(ctx, dbq.OauthloginLinkAppleParams{AppleID: claims.sub, UserID: id.ActorID})
		})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, struct {
		Success    bool   `json:"success"`
		AppleEmail string `json:"appleEmail"`
		AppleID    string `json:"appleId"`
	}{true, claims.email, claims.sub})
}

// unlink 解除綁定。field 是成功時的欄位名稱，新舊網址不同。
func (s *Service) unlink(method login.Method, missing, field string) access.Handler {
	return func(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
		result, err := login.From(s.d).RemoveAccountLoginMethod(r.Context(), id.ActorID, method)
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
