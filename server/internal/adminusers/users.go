package adminusers

import (
	"context"
	"errors"
	"fmt"
	"net/http"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/login"
	"github.com/es94111/AssetPilot/server/internal/userdata"
)

type user struct {
	ID           string  `json:"id"`
	Email        string  `json:"email"`
	DisplayName  string  `json:"displayName"`
	CreatedAt    *string `json:"createdAt"`
	GoogleID     string  `json:"googleId"`
	AppleLinked  bool    `json:"appleLinked"`
	HasPassword  bool    `json:"hasPassword"` // 密碼登入已停用，固定是 false
	IsAdmin      bool    `json:"isAdmin"`
	AdminRole    string  `json:"adminRole"`
	IsSuperAdmin bool    `json:"isSuperAdmin"`
}

func formatUser(u dbq.AdminUserRow, role string) user {
	isAdmin := truthy(u.IsAdmin)
	return user{
		ID: u.ID, Email: u.Email, DisplayName: u.DisplayName, CreatedAt: u.CreatedAt, GoogleID: text(u.GoogleID),
		AppleLinked: u.AppleLinked,
		IsAdmin:     isAdmin, AdminRole: role, IsSuperAdmin: auth.IsSuperAdmin(isAdmin, text(u.AdminRole)),
	}
}

// roleName 對應各處的 is_admin ? (isSuper ? "super" : "readonly") : none。
func roleName(u dbq.AdminUserRow, none string) string {
	switch isAdmin := truthy(u.IsAdmin); {
	case !isAdmin:
		return none
	case auth.IsSuperAdmin(isAdmin, text(u.AdminRole)):
		return "super"
	}
	return "readonly"
}

func (h handlers) listUsers(r *http.Request, _ auth.Identity) (*httpapi.Response, error) {
	rows, err := dbq.New(h.d.Store.Pool).AdminListUsers(r.Context())
	if err != nil {
		return nil, err
	}
	out := make([]user, len(rows))
	for i, row := range rows {
		u := dbq.AdminUserRow(row)
		out[i] = formatUser(u, roleName(u, ""))
	}
	return httpapi.JSON(http.StatusOK, out)
}

func (h handlers) createUser(*http.Request, auth.Identity) (*httpapi.Response, error) {
	return passwordDisabled()
}

var errRole = httpapi.Reject(http.StatusBadRequest, "adminRole 必須為 readonly 或 super")

// resolveAdminRole 對應 resolveAdminRoleUpdate，決定要寫入的 admin_role。
//
// 有送 adminRole 就必須是 readonly 或 super。沒送時，原本的管理員保留層級，
// 新升上來的只給 readonly，不能默默變成 super。不是管理員時存空字串。
func resolveAdminRole(isAdmin, provided bool, role any, current dbq.AdminUserRow) (string, error) {
	next := auth.AdminRole(truthy(current.IsAdmin), text(current.AdminRole))
	if provided {
		given, _ := role.(string)
		if next = lowerASCII(jsin.Trim(given)); next != "readonly" && next != "super" {
			return "", errRole
		}
	}
	switch {
	case !isAdmin:
		return "", nil
	case next == "":
		return "readonly", nil
	}
	return next, nil
}

// lowerASCII 只轉換英文字母。和合法值比對時，其他字元本來就不會相同。
func lowerASCII(s string) string {
	b := []byte(s)
	for i, c := range b {
		if 'A' <= c && c <= 'Z' {
			b[i] = c + 'a' - 'A'
		}
	}
	return string(b)
}

// recheckActor 在鎖內重新確認操作者仍是超級管理員。
//
// 兩位管理員同時互相降級時，兩個請求都已經通過入口的檢查。
// 先完成的那一個生效後，另一位已經沒有權限，不能再執行。
func recheckActor(ctx context.Context, tx pgx.Tx, actorID string) error {
	actor, err := dbq.New(tx).AdminUser(ctx, actorID)
	switch {
	case errors.Is(err, pgx.ErrNoRows):
		return httpapi.Reject(http.StatusUnauthorized, "使用者不存在")
	case err != nil:
		return err
	}
	switch roleName(actor, "") {
	case "super":
		return nil
	case "readonly":
		return httpapi.Reject(http.StatusForbidden, "一般管理員僅具讀取權限，無法執行此操作")
	}
	return httpapi.Reject(http.StatusForbidden, "需要管理員權限")
}

// promotes 表示這次修改會提高權限。降級、停用管理員和維持原狀都不算。
func promotes(before dbq.AdminUserRow, isAdmin bool, role string) bool {
	rank := map[string]int{"user": 0, "readonly": 1, "super": 2}
	next := "user"
	if isAdmin {
		next = role
	}
	return rank[next] > rank[roleName(before, "user")]
}

func (h handlers) updateUser(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ctx, target := r.Context(), r.PathValue("id")
	body := jsin.Read(r.Body, maxBody)
	isAdmin, ok := body["isAdmin"].(bool)
	if !ok {
		return nil, httpapi.Reject(http.StatusBadRequest, "缺少 isAdmin（需為布林值）")
	}
	given, provided := body["adminRole"]

	// 偷到舊登入的人若能直接升自己的帳號，本人撤銷登入也沒有用，所以權限提高時要先確認身分。
	// 要不要拒絕到鎖內才知道，但確認身分會查資料庫，不能放在交易裡。
	var unconfirmed error
	if isAdmin {
		unconfirmed = login.From(h.d).RequireReauth(r, id, nil)
		if _, refused := errors.AsType[*httpapi.RejectError](unconfirmed); unconfirmed != nil && !refused {
			return nil, unconfirmed
		}
	}

	var before, after dbq.AdminUserRow
	err := h.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		if err := userdata.LockAdmins(ctx, tx); err != nil {
			return err
		}
		if err := recheckActor(ctx, tx, id.ActorID); err != nil {
			return err
		}
		q := dbq.New(tx)
		var err error
		before, err = q.AdminUser(ctx, target)
		if errors.Is(err, pgx.ErrNoRows) {
			return httpapi.Reject(http.StatusNotFound, "使用者不存在")
		}
		if err != nil {
			return err
		}
		role, err := resolveAdminRole(isAdmin, provided, given, before)
		if err != nil {
			return err
		}
		lastAdmin, lastSuper, err := userdata.LastAdmin(ctx, tx, before)
		switch {
		case err != nil:
			return err
		case lastAdmin && !isAdmin:
			return httpapi.Reject(http.StatusBadRequest, "last_admin_protected")
		case lastSuper && role != "super":
			return httpapi.Reject(http.StatusBadRequest, "last_super_admin_protected")
		case unconfirmed != nil && promotes(before, isAdmin, role):
			return unconfirmed
		}
		// 等管理員鎖時本人可能已復原帳號。角色仍是超級管理員，也不能沿用已撤銷的登入。
		if err := auth.HoldLogin(ctx, tx, id); err != nil {
			return err
		}
		var flag int64
		if isAdmin {
			flag = 1
		}
		if err := q.AdminSetRole(ctx, dbq.AdminSetRoleParams{IsAdmin: flag, AdminRole: role, ID: target}); err != nil {
			return err
		}
		after, err = q.AdminUser(ctx, target)
		return err
	})
	if err != nil {
		return nil, err
	}

	h.d.Audit.SensitiveAction(r, id, "admin.user.role_change", "success", struct {
		UserID   string `json:"target_user_id"`
		Email    string `json:"target_email"`
		WasAdmin bool   `json:"was_admin"`
		IsAdmin  bool   `json:"is_admin"`
		OldRole  string `json:"old_role"`
		NewRole  string `json:"new_role"`
		Self     bool   `json:"self"`
	}{target, before.Email, truthy(before.IsAdmin), isAdmin, roleName(before, "user"), roleName(after, "user"), id.OwnerID == target})
	return httpapi.JSON(http.StatusOK, formatUser(after, auth.AdminRole(truthy(after.IsAdmin), text(after.AdminRole))))
}

func (h handlers) deleteUser(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	target := r.PathValue("id")
	// 刪除無法復原，偷到舊登入的人不能清掉所有人的資料。
	if err := login.From(h.d).RequireReauth(r, id, nil); err != nil {
		return nil, err
	}
	removed, err := userdata.DeleteUser(r.Context(), h.d, target, func(tx pgx.Tx, user dbq.AdminUserRow) error {
		if err := recheckActor(r.Context(), tx, id.ActorID); err != nil {
			return err
		}
		lastAdmin, lastSuper, err := userdata.LastAdmin(r.Context(), tx, user)
		switch {
		case err != nil:
			return err
		case lastAdmin:
			return httpapi.Reject(http.StatusBadRequest, "last_admin_protected")
		case lastSuper: // Node 沒有這項檢查，見 userdata.LastAdmin
			return httpapi.Reject(http.StatusBadRequest, "last_super_admin_protected")
		}
		return nil
	}, func(tx pgx.Tx) error {
		// 和自行刪除帳號相同，取得各領域的鎖後才確認操作者的登入。
		return auth.HoldLogin(r.Context(), tx, id)
	})
	if err != nil {
		return nil, err
	}
	h.d.Audit.SensitiveAction(r, id, "admin.user.delete", "success", struct {
		UserID   string `json:"target_user_id"`
		Email    string `json:"target_email"`
		WasAdmin bool   `json:"was_admin"`
		userdata.PhotosLeft
	}{target, removed.Email, truthy(removed.IsAdmin), removed.PhotosLeft()})
	out := struct {
		OK        bool   `json:"ok"`
		Warning   string `json:"warning,omitzero"`
		Photos    int    `json:"photosNotDeleted,omitzero"`
		KeyPrefix string `json:"photosKeyPrefix,omitzero"`
	}{OK: true}
	if n := removed.Photos.S3Failed; n > 0 {
		out.Photos, out.KeyPrefix = n, removed.Photos.S3Prefix
		out.Warning = fmt.Sprintf("帳號已刪除，但有 %d 張照片還留在 S3，請到儲存空間刪除 %s 開頭的檔案", n, out.KeyPrefix)
	}
	return httpapi.JSON(http.StatusOK, out)
}
