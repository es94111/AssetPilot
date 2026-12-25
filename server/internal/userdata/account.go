package userdata

import (
	"net/http"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/login"
)

const maxBody = 1 << 20

// notVerified 是沒有通過 VerifyStepUpReauth 的回應。
func notVerified(result login.StepUpReauthResult) error {
	return httpapi.RejectBody(result.Status, struct {
		Error          string `json:"error"`
		ReauthRequired bool   `json:"reauthRequired"`
	}{result.Error, result.ReauthRequired})
}

// deleteAccount 對應 POST /api/account/delete。刪除無法復原，所以先重新驗證本人，再核對信箱。
func (h handlers) deleteAccount(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body := jsin.Read(r.Body, maxBody)
	verified, err := login.From(h.d).VerifyStepUpReauth(r, id, body)
	if err != nil {
		return nil, err
	}
	if !verified.OK {
		return nil, notVerified(verified)
	}
	confirm := auth.NormalizeEmail(jsin.String(body["confirmEmail"]))
	removed, err := DeleteUser(r.Context(), h.d, id.OwnerID, func(tx pgx.Tx, user dbq.AdminUserRow) error {
		lastAdmin, lastSuper, err := LastAdmin(r.Context(), tx, user)
		switch {
		case err != nil:
			return err
		case lastAdmin:
			return httpapi.Reject(http.StatusBadRequest, "系統至少需保留一位管理員，請先指定其他管理員")
		case lastSuper: // Node 沒有這項檢查，見 LastAdmin
			return httpapi.Reject(http.StatusBadRequest, "系統至少需保留一位超級管理員，請先指定其他超級管理員")
		case confirm != auth.NormalizeEmail(user.Email):
			return httpapi.Reject(http.StatusBadRequest, "請輸入正確的帳號電子信箱以確認刪除")
		}
		return nil
	}, func(tx pgx.Tx) error {
		// 等鎖的期間本人可能已經復原帳號，被撤銷的登入不能刪除。刪除無法還原。
		return auth.HoldLogin(r.Context(), tx, id)
	})
	if err != nil {
		return nil, err
	}

	// 刪除之後才寫入，才會留下紀錄。Node 沒有傳入 isSuperAdmin，角色只會是 admin 或 user。
	id.IsAdmin, id.IsSuperAdmin = truthy(removed.IsAdmin), false
	h.d.Audit.SensitiveAction(r, id, "account.self_delete", "success", struct {
		UserID   string `json:"target_user_id"`
		Email    string `json:"target_email"`
		WasAdmin bool   `json:"was_admin"`
		Self     bool   `json:"self"`
		PhotosLeft
	}{id.OwnerID, auth.NormalizeEmail(removed.Email), id.IsAdmin, true, removed.PhotosLeft()})
	resp, err := httpapi.JSON(http.StatusOK, map[string]bool{"success": true})
	if err != nil {
		return nil, err
	}
	auth.ClearCookie(resp)
	return resp, nil
}
