package userdata

import (
	"context"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/store"
)

// LockAdmins 讓所有會減少管理員的操作排隊：改變權限、刪除使用者、自己刪除帳號。
//
// 要在讀取管理員人數之前取得。兩位管理員同時互相降級時，後到的會看到前一個的結果，
// 才不會各自以為還有另一位而把管理員全部移除。
func LockAdmins(ctx context.Context, tx pgx.Tx) error {
	return store.LockOwner(ctx, tx, "admin-users", "all")
}

// LastAdmin 回答 user 是不是最後一位管理員（admin），以及最後一位超級管理員（super）。
// 不是管理員時兩者都是 false。要先呼叫 LockAdmins。
//
// 刪除帳號時，Node 只檢查最後一位管理員。只剩唯讀管理員就沒有人能修改設定，
// 也沒有人能再指定超級管理員，所以 Go 的刪除也檢查 super。
func LastAdmin(ctx context.Context, tx pgx.Tx, user dbq.AdminUserRow) (admin, super bool, err error) {
	if !truthy(user.IsAdmin) {
		return false, false, nil
	}
	role := ""
	if user.AdminRole != nil {
		role = *user.AdminRole
	}
	n, err := dbq.New(tx).AdminCounts(ctx)
	return n.Admins <= 1, auth.IsSuperAdmin(true, role) && n.Supers <= 1, err
}

func truthy(v *int64) bool { return v != nil && *v != 0 }
