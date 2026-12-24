package account

import (
	"context"
	"errors"
	"net/http"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/store"
)

func (h handlers) sessions(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	list, err := h.d.Auth.ListSessions(r.Context(), id.ActorID, id.SessionID)
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, struct {
		Sessions []auth.SessionInfo `json:"sessions"`
	}{list})
}

// revokeSession 對找不到、別人的或已經登出的裝置也回 ok，與 Node 相同，不透露該識別碼是否存在。
func (h handlers) revokeSession(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	target := r.PathValue("id")
	if _, err := h.d.Auth.RevokeSession(r.Context(), h.d.Store.Pool, id.ActorID, target); err != nil {
		return nil, err
	}
	current := target == id.SessionID
	resp, err := httpapi.JSON(http.StatusOK, struct {
		OK      bool `json:"ok"`
		Current bool `json:"current"`
	}{true, current})
	if err == nil && current {
		auth.ClearCookie(resp)
	}
	return resp, err
}

// logout 不要求登入仍然有效，一律回 ok 並清掉 Cookie。資料庫連不上時也一樣，
// 使用者才不會停在無法登出的畫面。
func (h handlers) logout(r *http.Request) (*httpapi.Response, error) {
	if token := auth.CookieToken(r); token != "" {
		h.revokeToken(r.Context(), token)
	}
	resp, err := httpapi.JSON(http.StatusOK, map[string]bool{"ok": true})
	if err == nil {
		auth.ClearCookie(resp)
	}
	return resp, err
}

// revokeToken 只撤銷 token 自己的登入紀錄。簽章不對就什麼都不做，
// 否則任何人都能編造內容把別人登出。
func (h handlers) revokeToken(ctx context.Context, token string) {
	// 使用者按下登出後常會立刻關掉頁面，撤銷不能跟著請求取消。
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), 5*time.Second)
	defer cancel()
	claims, err := h.d.Auth.VerifyTokenAnyAge(ctx, token)
	if err != nil && !store.IsUnavailable(err) && ctx.Err() == nil {
		return // 無效的 token，沒有東西可以撤銷
	}
	if err == nil && claims.UserID != "" && claims.SessionID != "" {
		_, err = h.d.Auth.RevokeSession(ctx, h.d.Store.Pool, claims.UserID, claims.SessionID)
	}
	if err != nil {
		h.d.Log.Warn("登出時無法撤銷登入紀錄，只清掉瀏覽器的 Cookie", "err", err)
	}
}

func notFound(err error) error {
	if errors.Is(err, pgx.ErrNoRows) {
		return httpapi.Reject(http.StatusNotFound, "使用者不存在")
	}
	return err
}
