package login_test

import (
	"context"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/login"
	"github.com/es94111/AssetPilot/server/internal/oauthlogin"
	"github.com/es94111/AssetPilot/server/internal/userdata"
)

// userdata 和 oauthlogin 會匯入 login，只有外部測試套件可以同時用到兩邊。
func init() {
	login.RegisterMore = func(rt *httpapi.Router, d *core.Deps) {
		oauthlogin.RegisterAccount(rt, d)
		oauthlogin.RegisterLogin(rt, d)
		userdata.RegisterAccount(rt, d)
	}
	login.DeleteUser = func(ctx context.Context, d *core.Deps, userID string) error {
		_, err := userdata.DeleteUser(ctx, d, userID, func(pgx.Tx, dbq.AdminUserRow) error { return nil }, nil)
		return err
	}
}
