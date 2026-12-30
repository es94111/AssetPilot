package routes

import (
	"context"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ledger"
	"github.com/es94111/AssetPilot/server/internal/mailer"
	"github.com/es94111/AssetPilot/server/internal/push"
	"github.com/es94111/AssetPilot/server/internal/userdata"
)

func init() {
	add("ledgers", func(rt *httpapi.Router, d *core.Deps) {
		news := push.From(d)
		d.Ledger.Register(rt, d.Access, ledger.Links{
			Mail: mailer.From(d).SendLetter, Invited: news.Invited, Joined: news.Joined,
			CanRegister: func(ctx context.Context, email string) (bool, error) {
				denied, err := d.Auth.RegistrationDenied(ctx, d.Store.Pool, email)
				return denied == "", err
			},
		})
	})
	add("ledgers", userdata.RegisterLedgers)
}
